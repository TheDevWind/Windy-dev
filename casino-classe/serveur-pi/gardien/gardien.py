#!/usr/bin/env python3
"""
Gardien du Casino de la classe (Raspberry Pi, serveur à la maison, joignable de partout).

Un seul programme, lancé par systemd en root, derrière Caddy :
  1. le contrôle d'accès : Caddy lui demande, pour chaque requête, si l'appareil a le droit d'entrer
     (forward_auth sur /verifier). Un appareil est reconnu par un jeton gardé dans son navigateur ;
  2. la page « Demander l'accès » (/acces/) : on donne juste un nom, un admin valide ;
     le propriétaire enregistre ses appareils avec le code admin principal (/acces/proprio) ;
  3. le kill switch (/kill/…) : ordre signé par l'ESP32 depuis n'importe où, puis page noire pour
     tous sauf les appareils du propriétaire, et, selon la combinaison, extinction du Pi ;
  4. l'analyse : visiteurs (requêtes et volume, d'après le journal de Caddy), réseau de la maison
     (appareils, DNS, scans de ports), alertes.

Tout l'état est dans PostgreSQL (tables casino_net_*). L'admin du site modifie la base,
la base prévient le gardien (NOTIFY casino_net), le gardien vide son cache.

Dépendances : python3, python3-psycopg2, nftables, iproute2. Rien d'autre.
Mode test : GARDIEN_DRY=1 n'exécute ni nft ni l'extinction.
"""
import hashlib
import hmac
import ipaddress
import json
import logging
import os
import re
import secrets
import select
import subprocess
import threading
import time
from collections import defaultdict
from datetime import datetime, timezone
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import psycopg2
import psycopg2.extensions

log = logging.getLogger("gardien")


# ---------------------------------------------------------------- configuration
def load_env(path):
    conf = {}
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                conf[k.strip()] = v.strip().strip('"').strip("'")
    except FileNotFoundError:
        pass
    conf.update({k: v for k, v in os.environ.items() if k.startswith(("CASINO_", "GARDIEN_"))})
    return conf


def norm_mac(m):
    m = (m or "").strip().lower().replace("-", ":")
    return m if re.fullmatch(r"([0-9a-f]{2}:){5}[0-9a-f]{2}", m) else ""


C = load_env(os.environ.get("CASINO_ENV", "/etc/casino/casino.env"))
DRY = C.get("GARDIEN_DRY") == "1"
LAN = C.get("LAN_IF", "eth0")
OWNER_MAC = norm_mac(C.get("OWNER_MAC"))          # facultatif : seul cet ordinateur peut faire du SSH depuis la maison
KILL_SECRET = C.get("KILL_SECRET", "").encode()
DSN = C.get("GARDIEN_DSN", "dbname=casino user=gardien host=/var/run/postgresql")
PORT = int(C.get("GARDIEN_PORT", 8081))
BLACK_SECONDS = int(C.get("BLACK_SECONDS", 15))
SSH_FOR_ALL = C.get("SSH_FOR_ALL", "0") == "1"
DNS_LOG = C.get("DNS_LOG", "/var/log/casino-dns.log")
CADDY_LOG = C.get("CADDY_LOG", "/var/log/caddy/casino.json")
OUI_FILE = C.get("OUI_FILE", "/usr/share/ieee-data/oui.txt")
SITE_NAME = C.get("SITE_NAME", "Casino de la classe")
SCAN_PORTS = int(C.get("SCAN_PORTS", 12))          # ports différents en 30 s pour parler de scan
MAX_PENDING = int(C.get("MAX_PENDING", 40))         # demandes en attente au maximum (contre l'inondation)
COOKIE = "casino_appareil"
TRUSTED = {"127.0.0.1", "::1"}                      # Caddy et Tailscale, sur le Pi lui-même
# appli de contrôle pour téléphone (/controle/), fichiers à côté de ce programme
CONTROLE_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "controle")
CONTROLE_FILES = {"index.html": "text/html; charset=utf-8", "app.webmanifest": "application/manifest+json",
                  "sw.js": "text/javascript; charset=utf-8", "icone.svg": "image/svg+xml",
                  "icone-192.png": "image/png", "icone-512.png": "image/png"}
SERVICES = ("caddy", "casino-postgrest", "postgresql", "tailscaled", "dnsmasq")


# ---------------------------------------------------------------- base de données
_tl = threading.local()


def db():
    """Une connexion par thread, en autocommit."""
    c = getattr(_tl, "conn", None)
    if c is None or c.closed:
        c = psycopg2.connect(DSN)
        c.autocommit = True
        _tl.conn = c
    return c


def q(sql, args=(), one=False):
    for attempt in (1, 2):
        try:
            with db().cursor() as cur:
                cur.execute(sql, args)
                if cur.description is None:
                    return None
                rows = cur.fetchall()
                return (rows[0] if rows else None) if one else rows
        except psycopg2.OperationalError:
            _tl.conn = None
            if attempt == 2:
                raise
            time.sleep(1)


_alert_last = {}


def alert(kind, detail, level="info", dev=None, ip=None, every=600):
    """Enregistre une alerte, au plus une fois toutes les `every` secondes pour le même sujet."""
    key = (kind, dev or ip)
    now = time.time()
    if now - _alert_last.get(key, 0) < every:
        return
    _alert_last[key] = now
    log.info("alerte %s %s %s", level, kind, detail)
    q("insert into casino_net_alerts(level, kind, dev, ip, detail) values (%s,%s,%s,%s,%s)", (level, kind, dev, ip, detail))


def run(cmd, inp=None):
    return subprocess.run(cmd, input=inp, capture_output=True, text=True, timeout=20)


# ---------------------------------------------------------------- état en mémoire
class St:
    """Cache de la base, vidé dès que l'admin change quelque chose (et relu toutes les 30 s)."""
    lock = threading.Lock()
    lockdown = False
    closed = False          # fermeture prévue au calendrier (Admin → Onglets et horaires)
    closed_msg = None
    devices = {}            # hachage du jeton -> (id, statut, nom, ip)
    blocked_ips = set()
    loaded = 0

    @classmethod
    def load(cls, force=False):
        with cls.lock:
            if not force and time.time() - cls.loaded < 30:
                return
            cls.lockdown = bool(q("select lockdown from casino_net_state where id = 1", one=True)[0])
            try:
                cls.closed, cls.closed_msg = q("select casino_site_closed(), casino_site_message()", one=True)
                cls.closed = bool(cls.closed)
            except Exception:  # noqa: BLE001  (base pas encore mise à jour en v4)
                cls.closed, cls.closed_msg = False, None
            cls.devices = {h: (i, s, n, ip) for h, i, s, n, ip in
                           q("select token_hash, id, status, name, ip from casino_net_devices where kind = 'web' and token_hash is not null")}
            cls.blocked_ips = {ip for (ip,) in q("select ip from casino_net_devices where kind = 'ip' and status = 'bloque'")}
            cls.loaded = time.time()


def token_hash(tok):
    return hashlib.sha256(tok.encode()).hexdigest()


# ---------------------------------------------------------------- pages HTML
STYLE = """<style>
*{box-sizing:border-box;margin:0}body{min-height:100vh;display:grid;place-items:center;padding:24px;background:#0a0a0b;color:#f2efe8;
font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}main{width:100%;max-width:420px}
h1{font:400 44px/1.05 Georgia,'Times New Roman',serif;letter-spacing:-.01em;margin-bottom:10px}h1 em{color:#d6b67a}
p{color:#a9a59c;margin-bottom:22px}label{display:block;font-size:13px;color:#a9a59c;margin-bottom:8px}
input{width:100%;font:inherit;color:inherit;background:#141416;border:1px solid #2a2a2e;border-radius:12px;padding:14px 16px;min-height:48px}
input:focus-visible,button:focus-visible,a:focus-visible{outline:2px solid #d6b67a;outline-offset:2px}
button{width:100%;margin-top:12px;min-height:48px;font:600 16px system-ui,sans-serif;color:#1a1408;background:#d6b67a;border:0;border-radius:12px;cursor:pointer;transition:transform .12s}
button:active{transform:scale(.98)}button[disabled]{opacity:.6}.dot{display:inline-block;width:10px;height:10px;border-radius:50%;background:#d6b67a;margin-right:8px;animation:p 1.4s ease-in-out infinite}
@keyframes p{50%{opacity:.25}}@media (prefers-reduced-motion:reduce){.dot{animation:none}}small{display:block;color:#6f6c66;margin-top:18px;font-size:13px}
small a{color:#a9a59c}.err{color:#ff8a8a;margin-top:10px;min-height:1.5em}</style>"""

PORTAL_JS = """<script>
const f=document.getElementById('f'),e=document.getElementById('e');
async function poll(){try{const r=await fetch('/acces/statut',{cache:'no-store'});const j=await r.json();
 if(j.status==='autorise'||j.status==='proprio'){location.replace('/');return}
 if(j.status!==document.body.dataset.s){location.reload();return}}catch(_){} setTimeout(poll,4000)}
if(f){f.onsubmit=async ev=>{ev.preventDefault();const b=f.querySelector('button');b.disabled=true;e.textContent='';
 try{const r=await fetch(f.dataset.to,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(Object.fromEntries(new FormData(f)))});
 const j=await r.json();if(!r.ok)throw new Error(j.error||'Erreur');location.replace(j.go||'/acces/')}catch(x){e.textContent=x.message;b.disabled=false}}}
else if(document.body.dataset.poll)poll();
</script>"""

BLACK_PAGE = ('<!doctype html><html style="background:#000"><head><meta charset="utf-8"><title>.</title></head>'
              '<body style="background:#000;margin:0;min-height:100vh"><script>setInterval(()=>fetch("/acces/statut",{cache:"no-store"})'
              '.then(r=>r.json()).then(j=>{if(!j.lockdown)location.replace("/")}).catch(()=>{}),15000)</script></body></html>')


def closed_page(msg):
    return page(f'<h1>Casino <em>fermé</em></h1><p>{esc(msg) if msg else "Le casino est fermé pour le moment. Il rouvrira tout seul à l’heure prévue."}</p>'
                '<p style="margin:0"><span class="dot"></span>Cette page se recharge dès la réouverture.</p>'
                '<script>setInterval(()=>fetch("/acces/statut",{cache:"no-store"}).then(r=>r.json())'
                '.then(j=>{if(!j.closed&&!j.lockdown)location.replace("/")}).catch(()=>{}),20000)</script>')


def esc(s):
    return (s or "").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")


def page(body, status="", poll=False):
    head = (f'<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
            f'<meta name="robots" content="noindex"><title>{esc(SITE_NAME)}</title>{STYLE}</head>')
    return f'{head}<body data-s="{esc(status)}"{" data-poll=1" if poll else ""}><main>{body}</main>{PORTAL_JS}</body></html>'


def portal_page(status, name, closed):
    if status in ("bloque", "refuse"):
        return page('<h1>Accès <em>refusé</em></h1><p>Cet appareil n\'a pas accès au casino.</p>', status)
    if status == "demande":
        return page(f'<h1>Demande <em>envoyée</em></h1><p><span class="dot"></span>Merci {esc(name)}. Un admin doit valider ta demande. '
                    'Cette page s\'ouvrira toute seule dès que c\'est fait.</p><small>Tu peux fermer cette page et revenir plus tard.</small>', status, True)
    if status == "suspendu":
        return page('<h1>Accès <em>fermé</em></h1><p><span class="dot"></span>Ton accès a été fermé pour le moment. '
                    'L\'admin le rouvrira : cette page s\'ouvrira toute seule.</p>', status, True)
    if status in ("autorise", "proprio"):
        return page('<h1>Accès <em>accordé</em></h1><p>Ouverture du casino…</p><script>setTimeout(()=>location.replace("/"),600)</script>', status)
    if closed:
        return page('<h1>Casino <em>fermé</em></h1><p>Les demandes d\'accès sont fermées pour le moment.</p>'
                    '<small><a href="/acces/proprio">Propriétaire</a></small>', "ferme")
    return page('<h1>Demande <em>l\'accès</em></h1><p>Ce casino est réservé à la classe. Donne ton nom : un admin validera ta demande.</p>'
                '<form id="f" data-to="/acces/demande"><label for="n">Ton nom</label>'
                '<input id="n" name="name" required minlength="2" maxlength="30" autocomplete="name" autofocus>'
                '<button>Demander l\'accès</button><div class="err" id="e" role="alert"></div></form>'
                '<small>Ton appareil est reconnu grâce à un cookie, rien d\'autre. <a href="/acces/proprio">Propriétaire</a></small>')


def owner_page():
    return page('<h1>Appareil du <em>propriétaire</em></h1><p>Entre le code admin principal pour que cet appareil passe toujours, '
                'même pendant le kill switch.</p><form id="f" data-to="/acces/proprio"><label for="c">Code admin principal</label>'
                '<input id="c" name="code" type="password" required autocomplete="off" autofocus>'
                '<button>Enregistrer cet appareil</button><div class="err" id="e" role="alert"></div></form>'
                '<small><a href="/acces/">Retour</a></small>')


# ---------------------------------------------------------------- serveur HTTP (derrière Caddy, sur 127.0.0.1)
_nonces = {}
_bad = defaultdict(list)          # (sujet, ip) -> instants des échecs
_reqs = defaultdict(list)         # ip -> instants des demandes d'accès


def too_many(kind, ip, limit, window):
    now = time.time()
    lst = _bad[(kind, ip)] = [t for t in _bad[(kind, ip)] if now - t < window]
    return len(lst) >= limit


def kill_sig(mode, nonce):
    return hmac.new(KILL_SECRET, f"casino-kill:{mode}:{nonce}".encode(), hashlib.sha256).hexdigest()


def browser_of(ua):
    ua = ua or ""
    osn = next((n for k, n in (("iPhone", "iPhone"), ("iPad", "iPad"), ("Android", "Android"), ("Windows", "Windows"),
                               ("Mac OS", "Mac"), ("CrOS", "Chromebook"), ("Linux", "Linux")) if k in ua), "Appareil inconnu")
    br = next((n for k, n in (("Edg/", "Edge"), ("OPR/", "Opera"), ("Firefox/", "Firefox"), ("Chrome/", "Chrome"),
                              ("Safari/", "Safari")) if k in ua), "")
    return f"{osn}{' · ' + br if br else ''}"


class H(BaseHTTPRequestHandler):
    server_version = "casino"
    sys_version = ""
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        log.debug("%s %s", self.client_ip(), fmt % args)

    # --- qui est-ce ?
    def client_ip(self):
        """IP du visiteur : on remonte X-Forwarded-For depuis la droite en sautant le Pi lui-même (Caddy, Tailscale)."""
        hops = [h.strip() for h in (self.headers.get("X-Forwarded-For") or "").split(",") if h.strip()]
        hops.append(self.client_address[0])
        for h in reversed(hops):
            if h not in TRUSTED:
                try:
                    return str(ipaddress.ip_address(h))
                except ValueError:
                    return None
        return None      # venu de Tailscale sans adresse transmise

    def device(self):
        """(hachage, id, statut, nom) de l'appareil d'après son cookie, ou (None, None, None, None)."""
        c = SimpleCookie()
        try:
            c.load(self.headers.get("Cookie") or "")
        except Exception:  # noqa: BLE001
            pass
        tok = c[COOKIE].value if COOKIE in c else ""
        if not re.fullmatch(r"[A-Za-z0-9_-]{20,64}", tok):
            return None, None, None, None
        h = token_hash(tok)
        St.load()
        d = St.devices.get(h)
        return (h, d[0], d[1], d[2]) if d else (None, None, None, None)

    def https(self):
        return (self.headers.get("X-Forwarded-Proto") or "").lower() == "https"

    # --- réponses
    def send(self, code, body, ctype="text/html; charset=utf-8", headers=()):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for k, v in headers:
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def json(self, code, obj, headers=()):
        self.send(code, json.dumps(obj, ensure_ascii=False), "application/json; charset=utf-8", headers)

    def body_json(self):
        raw = self._body.decode("utf-8", "replace")
        return json.loads(raw) if raw.startswith("{") else {k: v[0] for k, v in parse_qs(raw).items()}

    def set_cookie(self, tok):
        return ("Set-Cookie", f"{COOKIE}={tok}; Path=/; Max-Age=31536000; HttpOnly; SameSite=Lax{'; Secure' if self.https() else ''}")

    # --- routes
    def do_GET(self):
        p = urlparse(self.path).path
        if p == "/verifier":
            return self.verify()
        if p == "/acces/statut":
            _, _, st, _ = self.device()
            return self.json(200, {"status": st or "nouveau", "lockdown": St.lockdown and st != "proprio",
                                   "closed": St.closed and st != "proprio"})
        if p == "/acces/proprio":
            return self.send(200, owner_page())
        if p in ("/acces", "/acces/"):
            _, _, st, name = self.device()
            if St.lockdown and st != "proprio":
                return self.send(503, BLACK_PAGE)
            return self.send(200, portal_page(st, name, St.lockdown))
        if p == "/kill/challenge":
            return self.challenge()
        if p == "/kill/ping":
            return self.send(200, "verrouille" if St.lockdown else "normal", "text/plain")
        if p == "/controle":
            return self.send(301, "", "text/plain", [("Location", "/controle/")])
        if p == "/controle/etat":
            return self.owner_only() and self.json(200, server_status())
        if p.startswith("/controle/"):
            return self.controle_file(p[len("/controle/"):] or "index.html")
        self.send(404, "", "text/plain")

    do_HEAD = do_GET

    def do_POST(self):
        p = urlparse(self.path).path
        # le corps est toujours lu en entier : la connexion avec Caddy est réutilisée pour la requête suivante
        n = int(self.headers.get("Content-Length") or 0)
        if n > 4096:
            self.close_connection = True
            return self.json(413, {"error": "Trop long"})
        self._body = self.rfile.read(n)
        try:
            if p == "/acces/demande":
                return self.request_access()
            if p == "/acces/proprio":
                return self.enrol_owner()
            if p == "/kill":
                return self.kill()
            if p == "/controle/action":
                return self.control_action()
        except (ValueError, json.JSONDecodeError):
            return self.json(400, {"error": "Demande illisible"})
        self.send(404, "", "text/plain")

    def verify(self):
        """Appelé par Caddy (forward_auth) avant chaque requête du site."""
        uri = self.headers.get("X-Forwarded-Uri") or "/"
        api = uri.startswith("/rest/")
        ip = self.client_ip()
        h, dev, st, _ = self.device()
        if st == "proprio":
            return self.send(200, "", "text/plain", [("X-Casino-Device", dev)])
        if St.lockdown:
            if api:
                return self.json(503, {"lockdown": True, "message": "Serveur fermé"})
            return self.send(503, BLACK_PAGE)
        if St.closed and st == "autorise":
            if api:
                return self.json(503, {"closed": True, "message": St.closed_msg or "Le casino est fermé pour le moment"})
            return self.send(503, closed_page(St.closed_msg))
        if (ip and ip in St.blocked_ips) or st in ("bloque", "refuse"):
            if api:
                return self.json(403, {"message": "Accès refusé"})
            return self.send(403, portal_page("bloque", None, False))
        if st == "autorise":
            if ip and St.devices.get(h, (None,) * 4)[3] != ip:
                q("update casino_net_devices set ip = %s where id = %s", (ip, dev))
                St.devices[h] = St.devices[h][:3] + (ip,)
            return self.send(200, "", "text/plain", [("X-Casino-Device", dev)])
        if api:
            return self.json(401, {"message": "Accès pas encore validé par un admin"})
        self.send(302, "", "text/plain", [("Location", "/acces/")])

    def request_access(self):
        ip = self.client_ip() or "?"
        h, dev, st, _ = self.device()
        if St.lockdown:
            return self.json(403, {"error": "Les demandes d'accès sont fermées pour le moment."})
        if (ip in St.blocked_ips) or st in ("bloque", "refuse"):
            return self.json(403, {"error": "Accès refusé."})
        if st in ("demande", "autorise", "proprio", "suspendu"):
            return self.json(200, {"status": st, "go": "/acces/"})
        name = re.sub(r"\s+", " ", str(self.body_json().get("name", ""))).strip()[:30]
        if len(name) < 2:
            return self.json(400, {"error": "Écris ton nom (2 caractères minimum)."})
        now = time.time()
        _reqs[ip] = [t for t in _reqs[ip] if now - t < 3600]
        if len(_reqs[ip]) >= 5:
            alert("inondation", "Trop de demandes d'accès depuis la même adresse", "attention", ip=ip, every=3600)
            return self.json(429, {"error": "Trop de demandes depuis cette connexion. Réessaie plus tard."})
        if q("select count(*) from casino_net_devices where status = 'demande'", one=True)[0] >= MAX_PENDING:
            alert("inondation", f"{MAX_PENDING} demandes en attente : les nouvelles sont refusées", "grave", every=3600)
            return self.json(429, {"error": "Trop de demandes en attente. Réessaie plus tard."})
        _reqs[ip].append(now)
        tok = secrets.token_urlsafe(24)
        th = token_hash(tok)
        dev = "w-" + th[:12]
        ua = (self.headers.get("User-Agent") or "")[:200]
        q("""insert into casino_net_devices(id, kind, token_hash, name, ip, vendor, status, user_agent, requested_at)
             values (%s,'web',%s,%s,%s,%s,'demande',%s,now())""", (dev, th, name, ip, browser_of(ua), ua))
        St.load(force=True)
        alert("demande", f"Nouvelle demande d'accès : {name}", "attention", dev=dev, ip=ip, every=0)
        self.json(200, {"status": "demande", "go": "/acces/"}, [self.set_cookie(tok)])

    def enrol_owner(self):
        ip = self.client_ip() or "?"
        if too_many("proprio", ip, 5, 600):
            return self.json(429, {"error": "Trop d'essais. Réessaie dans 10 minutes."})
        code = str(self.body_json().get("code", ""))[:200]
        try:
            ok = bool(code) and q("select coalesce((casino_admin_who(%s)->>'owner')::boolean, false)", (code,), one=True)[0]
        except psycopg2.Error:
            ok = False
        if not ok:
            _bad[("proprio", ip)].append(time.time())
            alert("proprio_refuse", "Code admin principal faux sur la page propriétaire", "grave", ip=ip, every=60)
            return self.json(403, {"error": "Code incorrect."})
        h, dev, _, _ = self.device()
        ua = (self.headers.get("User-Agent") or "")[:200]
        tok = None
        if dev:
            q("update casino_net_devices set status = 'proprio', decided_at = now() where id = %s", (dev,))
        else:
            tok = secrets.token_urlsafe(24)
            th = token_hash(tok)
            dev = "w-" + th[:12]
            q("""insert into casino_net_devices(id, kind, token_hash, name, ip, vendor, status, user_agent, decided_at)
                 values (%s,'web',%s,'Propriétaire',%s,%s,'proprio',%s,now())""", (dev, th, ip, browser_of(ua), ua))
        St.load(force=True)
        alert("proprio", "Nouvel appareil du propriétaire enregistré", "attention", dev=dev, ip=ip, every=0)
        self.json(200, {"status": "proprio", "go": "/"}, [self.set_cookie(tok)] if tok else [])

    def challenge(self):
        now = time.time()
        for k in [k for k, t in _nonces.items() if t < now]:
            del _nonces[k]
        if len(_nonces) > 50:
            return self.send(429, "trop de demandes", "text/plain")
        n = secrets.token_hex(16)
        _nonces[n] = now + 20          # un défi vaut 20 secondes et sert une seule fois
        self.send(200, n, "text/plain")

    def kill(self):
        ip = self.client_ip() or "?"
        if too_many("kill", ip, 5, 60):
            return self.send(429, "bloqué une minute", "text/plain")
        data = self.body_json()
        nonce, sig, mode = str(data.get("nonce", "")), str(data.get("sig", "")), str(data.get("mode", ""))
        ok = (bool(KILL_SECRET) and mode in ("verrou", "extinction")
              and _nonces.pop(nonce, 0) >= time.time() and hmac.compare_digest(sig.lower(), kill_sig(mode, nonce)))
        if not ok:
            _bad[("kill", ip)].append(time.time())
            alert("kill_refuse", "Ordre de kill switch refusé (signature ou défi invalide)", "grave", ip=ip, every=60)
            return self.send(403, "refusé", "text/plain")
        self.send(200, "ok", "text/plain")
        threading.Thread(target=lockdown, args=(mode, ip), daemon=True).start()

    # --- appli de contrôle (téléphone du propriétaire)
    def controle_file(self, name):
        if name not in CONTROLE_FILES:
            return self.send(404, "", "text/plain")
        try:
            with open(os.path.join(CONTROLE_DIR, name), "rb") as f:
                data = f.read()
        except FileNotFoundError:
            return self.send(404, "", "text/plain")
        extra = [("Service-Worker-Allowed", "/controle/")] if name == "sw.js" else []
        self.send(200, data, CONTROLE_FILES[name], extra)

    def owner_only(self):
        """Vrai pour un appareil du propriétaire ; sinon répond 403 et renvoie faux."""
        _, dev, st, _ = self.device()
        if st == "proprio":
            self._dev = dev
            return True
        self.json(403, {"error": "Cet appareil n'est pas enregistré comme appareil du propriétaire."})
        return False

    def control_action(self):
        # en-tête obligatoire : un autre site ne peut pas l'ajouter sans autorisation (CORS), donc pas de clic piégé
        if self.headers.get("X-Casino-Controle") != "1":
            return self.json(403, {"error": "Demande refusée"})
        if not self.owner_only():
            return
        ip = self.client_ip() or "?"
        data = self.body_json()
        act, dev = str(data.get("action", "")), str(data.get("id", ""))[:40]
        if act == "suspendre":
            if St.lockdown:
                return self.json(200, {"ok": True, "message": "Les accès sont déjà suspendus."})
            lockdown("pause", ip)
            return self.json(200, {"ok": True, "message": "Accès suspendus : page noire pour tout le monde sauf toi."})
        if act == "rouvrir":
            q("update casino_net_state set lockdown = false, lockdown_mode = null where id = 1")
            St.load(force=True)
            n = q("select count(*) from casino_net_devices where status = 'suspendu'", one=True)[0]
            alert("deverrouillage", "Casino rouvert depuis l'appli de contrôle", "info", ip=ip, every=0)
            msg = "Casino rouvert." + (f" {n} visiteur{'s' if n > 1 else ''} encore suspendu{'s' if n > 1 else ''} après le kill switch : "
                                       "rouvre-les un par un." if n else "")
            return self.json(200, {"ok": True, "message": msg})
        if act in ("autoriser", "refuser"):
            new = "autorise" if act == "autoriser" else "refuse"
            row = q("update casino_net_devices set status = %s, decided_at = now() where id = %s and kind = 'web' "
                    "and status in ('demande', 'suspendu') returning name", (new, dev), one=True)
            if not row:
                return self.json(404, {"error": "Appareil introuvable ou déjà traité."})
            St.load(force=True)
            return self.json(200, {"ok": True, "message": f"{row[0] or 'Appareil'} : {'accès autorisé' if new == 'autorise' else 'refusé'}."})
        if act in ("redemarrer", "eteindre"):
            alert("alimentation", f"{'Redémarrage demandé' if act == 'redemarrer' else 'Extinction demandée'} depuis l'appli de contrôle",
                  "attention", ip=ip, every=0)
            self.json(200, {"ok": True, "message": "Le Pi redémarre. Retour dans une minute environ." if act == "redemarrer"
                            else "Le Pi s'éteint. Pour le rallumer, il faut couper puis remettre son courant."})
            threading.Thread(target=power, args=("reboot" if act == "redemarrer" else "poweroff",), daemon=True).start()
            return
        self.json(400, {"error": "Action inconnue"})


# ---------------------------------------------------------------- kill switch
def lockdown(mode, from_ip):
    """Page noire pour tous sauf les appareils du propriétaire ; en mode « extinction », le Pi s'éteint ensuite.
    En mode « pause » (appli de contrôle), les visiteurs gardent leur accès pour la réouverture."""
    log.warning("VERROUILLAGE (%s) depuis %s", mode, from_ip)
    q("update casino_net_state set lockdown = true, lockdown_at = now(), lockdown_mode = %s where id = 1", (mode,))
    if mode != "pause":
        # kill switch : chacun devra être rouvert à la main par le propriétaire
        q("update casino_net_devices set status = 'suspendu', decided_at = now() where status in ('autorise', 'demande')")
    St.load(force=True)
    if mode == "pause":
        alert("pause", "Accès suspendus depuis l'appli de contrôle", "attention", ip=from_ip, every=0)
        return
    what = "page noire, tout fermé sauf le propriétaire" + (", extinction" if mode == "extinction" else "")
    alert("kill_switch", f"Kill switch déclenché depuis {from_ip} : {what}", "grave", ip=from_ip, every=0)
    if mode != "extinction":
        return
    time.sleep(BLACK_SECONDS)                 # le temps que les pages ouvertes passent au noir
    power("poweroff", wait=0)


def power(what, wait=1.5):
    """Redémarre (reboot) ou éteint (poweroff) le Pi, après avoir laissé partir la réponse HTTP."""
    time.sleep(wait)
    run(["sync"])
    if DRY:
        log.warning("(test) %s simulé", what)
    else:
        subprocess.Popen(["systemctl", what])


def _read(path, default=""):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return default


def server_status():
    """État du Pi et du casino pour l'appli de contrôle."""
    mem = dict((l.split(":")[0], int(l.split()[1]) * 1024) for l in _read("/proc/meminfo").splitlines() if l.split()[1:2])
    du = os.statvfs("/")
    temp = _read("/sys/class/thermal/thermal_zone0/temp").strip()
    try:
        load = [float(x) for x in _read("/proc/loadavg", "0 0 0").split()[:3]]
    except ValueError:
        load = [0, 0, 0]
    act = run(["systemctl", "is-active", *SERVICES]).stdout.split() if not DRY else ["active"] * len(SERVICES)
    lock, mode, since = q("select lockdown, lockdown_mode, lockdown_at from casino_net_state where id = 1", one=True)
    counts = dict(q("select status, count(*) from casino_net_devices where kind = 'web' group by status"))
    visitors = q("select count(distinct dev) from casino_net_traffic where at > now() - interval '1 hour'", one=True)[0]
    waiting = q("""select id, name, status, ip, vendor, coalesce(requested_at, decided_at, first_seen) from casino_net_devices
                   where kind = 'web' and status in ('demande', 'suspendu')
                   order by status, coalesce(requested_at, decided_at, first_seen) desc limit 50""")
    alerts = q("select at, level, detail from casino_net_alerts order by at desc limit 6")
    unseen = q("select count(*) from casino_net_alerts where not seen", one=True)[0]
    iso = lambda t: t.isoformat() if t else None  # noqa: E731
    return {
        "lockdown": bool(lock), "mode": mode, "since": iso(since),
        "uptime": int(float(_read("/proc/uptime", "0").split()[0] or 0)),
        "temp": round(int(temp) / 1000, 1) if temp.isdigit() else None,
        "load": load, "cpus": os.cpu_count() or 1,
        "mem": {"total": mem.get("MemTotal", 0), "used": mem.get("MemTotal", 0) - mem.get("MemAvailable", 0)},
        "disk": {"total": du.f_blocks * du.f_frsize, "used": (du.f_blocks - du.f_bfree) * du.f_frsize},
        "services": {s: (act[i] if i < len(act) else "inconnu") for i, s in enumerate(SERVICES)},
        "counts": {"autorise": counts.get("autorise", 0), "demande": counts.get("demande", 0),
                   "suspendu": counts.get("suspendu", 0), "proprio": counts.get("proprio", 0), "visiteurs_1h": visitors},
        "waiting": [{"id": i, "name": n, "status": s, "ip": ip, "device": v, "at": iso(t)} for i, n, s, ip, v, t in waiting],
        "alerts": [{"at": iso(t), "level": lv, "detail": d} for t, lv, d in alerts], "unseen": unseen,
    }


# ---------------------------------------------------------------- pare-feu du réseau de la maison
def ruleset():
    """Protège le Pi sur le réseau de la maison. Le contrôle d'accès au site, lui, se fait dans /verifier."""
    L = f'iifname "{LAN}"'
    r = ["table inet casino {",
         "  set probes { type ipv4_addr . inet_service; size 65535; flags dynamic,timeout; timeout 30s; }",
         "  chain inp {",
         "    type filter hook input priority -5; policy accept;",
         '    iif "lo" accept',
         f"    {L} meta l4proto {{ tcp, udp }} ct state new add @probes {{ ip saddr . th dport }}",
         # services internes : seulement sur le Pi lui-même (Caddy et Tailscale y accèdent en local)
         f"    {L} tcp dport {{ 3000, 5432, {PORT} }} drop"]
    if OWNER_MAC and not SSH_FOR_ALL:
        r.append(f"    {L} tcp dport 22 ether saddr != {OWNER_MAC} drop")
    r += ["  }", "}"]
    return "\n".join(r) + "\n"


def apply_firewall():
    txt = "add table inet casino\ndelete table inet casino\n" + ruleset()
    if DRY:
        with open(C.get("GARDIEN_DRY_OUT", "/tmp/gardien-ruleset.nft"), "w", encoding="utf-8") as f:
            f.write(txt)
        return
    r = run(["nft", "-f", "-"], inp=txt)
    if r.returncode:
        log.error("nft a refusé le jeu de règles : %s", r.stderr.strip())
    else:
        log.info("pare-feu de la maison en place")


def nft_probes():
    if DRY:
        return []
    r = run(["nft", "-j", "list", "set", "inet", "casino", "probes"])
    try:
        data = json.loads(r.stdout or "{}")
    except json.JSONDecodeError:
        return []
    out = []
    for obj in data.get("nftables", []):
        for e in (obj.get("set") or {}).get("elem", []) or []:
            val = e["elem"]["val"] if isinstance(e, dict) and "elem" in e else e
            if isinstance(val, dict) and "concat" in val and len(val["concat"]) == 2:
                out.append(tuple(val["concat"]))
    return out


# ---------------------------------------------------------------- réseau de la maison
def neigh_table():
    """Table ARP/NDP du Pi : [(ip, mac, état)]. Ne contient que les appareils qui ont parlé au Pi (passif)."""
    if DRY and C.get("GARDIEN_NEIGH"):
        with open(C["GARDIEN_NEIGH"], encoding="utf-8") as f:
            data = json.load(f)
    else:
        data = json.loads(run(["ip", "-j", "neigh", "show", "dev", LAN]).stdout or "[]")
    out = []
    for n in data:
        mac = norm_mac(n.get("lladdr"))
        st = (n.get("state") or ["?"])[0]
        if mac and n.get("dst") and st not in ("FAILED", "INCOMPLETE"):
            out.append((n["dst"], mac, st))
    return out


_neigh = {"t": 0, "ip2mac": {}}


def mac_for_ip(ip):
    if time.time() - _neigh["t"] > 3 or ip not in _neigh["ip2mac"]:
        try:
            _neigh["ip2mac"] = {i: m for i, m, _ in neigh_table()}
            _neigh["t"] = time.time()
        except Exception as e:  # noqa: BLE001
            log.warning("table ARP illisible : %s", e)
    return _neigh["ip2mac"].get(ip)


def gateway_mac():
    try:
        if DRY:
            return norm_mac(C.get("GARDIEN_GW_MAC"))
        r = json.loads(run(["ip", "-j", "route", "show", "default"]).stdout or "[]")
        gw = r[0]["gateway"] if r else None
        return (mac_for_ip(gw) or "") if gw else ""
    except Exception:  # noqa: BLE001
        return ""


_oui = None


def vendor_of(mac):
    global _oui
    if int(mac[:2], 16) & 2:
        return "Adresse aléatoire (téléphone ou ordinateur récent)"
    if _oui is None:
        _oui = {}
        try:
            with open(OUI_FILE, encoding="utf-8", errors="ignore") as f:
                for line in f:
                    m = re.match(r"^([0-9A-F]{2}-[0-9A-F]{2}-[0-9A-F]{2})\s+\(hex\)\s+(.+)$", line.strip())
                    if m:
                        _oui[m.group(1).replace("-", ":").lower()] = m.group(2).strip()
        except FileNotFoundError:
            pass
    return _oui.get(mac[:8], "Fabricant inconnu")


class Tail:
    """Lit un journal au fil de l'eau, en suivant les rotations."""

    def __init__(self, path):
        self.path, self.pos, self.ino = path, None, None

    def lines(self):
        try:
            st = os.stat(self.path)
        except FileNotFoundError:
            return []
        if self.ino != st.st_ino or (self.pos or 0) > st.st_size:
            self.pos = st.st_size if self.ino is None else 0     # au démarrage on part de la fin
            self.ino = st.st_ino
        with open(self.path, encoding="utf-8", errors="ignore") as f:
            f.seek(self.pos)
            out = f.readlines()
            self.pos = f.tell()
        return out


class Analyse:
    ip_owner = {}          # ip -> (mac, instant) pour repérer une IP reprise par une autre MAC
    dns_log = Tail(DNS_LOG)
    web_log = Tail(CADDY_LOG)

    @classmethod
    def neighbours(cls):
        gw = gateway_mac()
        known = {i: ip for i, ip in q("select id, ip from casino_net_devices where kind = 'lan'")}
        now = time.time()
        for ip, mac, state in neigh_table():
            if mac not in known:
                q("insert into casino_net_devices(id, kind, ip, vendor, status, name) values (%s,'lan',%s,%s,'vu',%s) on conflict do nothing",
                  (mac, ip, vendor_of(mac), "Box / routeur" if mac == gw else None))
                alert("nouvel_appareil", f"Nouvel appareil sur le réseau de la maison ({vendor_of(mac)})", "info", dev=mac, ip=ip, every=86400)
                known[mac] = ip
            elif known[mac] != ip or state in ("REACHABLE", "DELAY", "PROBE"):
                q("update casino_net_devices set ip = %s, last_seen = case when %s then now() else last_seen end where id = %s",
                  (ip, state in ("REACHABLE", "DELAY", "PROBE"), mac))
            prev = cls.ip_owner.get(ip)
            if prev and prev[0] != mac and now - prev[1] < 600 and mac != gw:
                alert("usurpation", f"L'adresse {ip} est passée d'une MAC à une autre en moins de 10 min (possible usurpation ARP)",
                      "grave", dev=mac, ip=ip, every=600)
            cls.ip_owner[ip] = (mac, now)

    @classmethod
    def web(cls):
        """Requêtes et volume par visiteur, d'après le journal JSON de Caddy (en-tête X-Casino-Device ajouté par /verifier)."""
        per = defaultdict(lambda: [0, 0, 0])
        for line in cls.web_log.lines():
            try:
                e = json.loads(line)
                dev = (e.get("resp_headers", {}).get("X-Casino-Device") or [""])[0]
                if not dev:
                    continue
                req = e.get("request", {})
                rx = int((req.get("headers", {}).get("Content-Length") or ["0"])[0] or 0) + len(req.get("uri", "")) + 300
                minute = datetime.fromtimestamp(int(e["ts"]) // 60 * 60, timezone.utc)
                v = per[(dev, minute)]
                v[0] += rx
                v[1] += int(e.get("size") or 0)
                v[2] += 1
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
        seen = set()
        for (dev, minute), (rx, tx, hits) in per.items():
            q("""insert into casino_net_traffic(dev, at, rx, tx, hits) values (%s,%s,%s,%s,%s)
                 on conflict (dev, at) do update set rx = casino_net_traffic.rx + excluded.rx,
                   tx = casino_net_traffic.tx + excluded.tx, hits = casino_net_traffic.hits + excluded.hits""",
              (dev, minute, rx, tx, hits))
            seen.add(dev)
        for dev in seen:
            q("update casino_net_devices set last_seen = now() where id = %s", (dev,))

    @classmethod
    def probes(cls):
        ports = defaultdict(set)
        for ip, port in nft_probes():
            ports[ip].add(port)
        for ip, ps in ports.items():
            if len(ps) >= SCAN_PORTS:
                alert("scan", f"Scan de ports depuis la maison : {len(ps)} ports différents essayés en 30 s", "grave",
                      dev=mac_for_ip(ip), ip=ip)

    @classmethod
    def dns(cls):
        counts = defaultdict(int)
        for line in cls.dns_log.lines():
            m = re.search(r"query\[(A|AAAA|HTTPS|CNAME)\] (\S+) from (\S+)", line)
            if m:
                dom = m.group(2).lower().rstrip(".")
                mac = mac_for_ip(m.group(3))
                if mac and "." in dom and not dom.endswith((".arpa", ".local", ".lan", ".home")):
                    counts[(mac, dom[-120:])] += 1
        for (mac, dom), n in counts.items():
            q("""insert into casino_net_dns(dev, domain, day, hits) values (%s,%s,current_date,%s)
                 on conflict (dev, domain, day) do update set hits = casino_net_dns.hits + excluded.hits""", (mac, dom, n))

    @classmethod
    def housekeeping(cls):
        ph = q("select pending_hours from casino_net_state where id = 1", one=True)[0]
        if ph:
            rows = q("""update casino_net_devices set status = 'bloque', decided_at = now()
                         where status = 'demande' and requested_at < now() - make_interval(hours => %s) returning id""", (ph,))
            for (dev,) in rows:
                alert("demande_expiree", f"Demande sans réponse depuis {ph} h : appareil bloqué", "attention", dev=dev, every=0)
            if rows:
                St.load(force=True)
        try:  # prêts en retard : intérêts du jour, puis saisies (casino v4)
            q("select casino_loans_tick()")
        except Exception as e:  # noqa: BLE001
            log.warning("prêts : %s", e)
        q("delete from casino_net_traffic where at < now() - interval '7 days'")
        q("delete from casino_net_dns where day < current_date - 30")
        q("delete from casino_net_alerts where at < now() - interval '30 days'")
        # demandes jamais validées, vieilles d'un mois : on les oublie
        q("delete from casino_net_devices where kind = 'web' and status in ('demande','refuse') and requested_at < now() - interval '30 days'")


def analysis_loop():
    n = 0
    while True:
        for step in (Analyse.web, Analyse.neighbours, Analyse.probes, Analyse.dns):
            try:
                step()
            except Exception as e:  # noqa: BLE001
                log.exception("analyse %s : %s", step.__name__, e)
        if n % 60 == 0:
            try:
                Analyse.housekeeping()
            except Exception as e:  # noqa: BLE001
                log.exception("ménage : %s", e)
        n += 1
        time.sleep(10)


def listen_loop():
    """Vide le cache dès que l'admin change quelque chose (NOTIFY casino_net)."""
    while True:
        try:
            conn = psycopg2.connect(DSN)
            conn.set_isolation_level(psycopg2.extensions.ISOLATION_LEVEL_AUTOCOMMIT)
            conn.cursor().execute("LISTEN casino_net")
            while True:
                if select.select([conn], [], [], 30)[0]:
                    conn.poll()
                    if conn.notifies:
                        conn.notifies.clear()
                        St.load(force=True)
                        log.info("changement dans l'admin pris en compte")
        except Exception as e:  # noqa: BLE001
            log.warning("connexion à la base perdue (%s), nouvel essai dans 5 s", e)
            time.sleep(5)


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    if len(KILL_SECRET) < 16:
        raise SystemExit("KILL_SECRET manquant ou trop court (32 caractères conseillés)")
    St.load(force=True)
    apply_firewall()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    srv.daemon_threads = True
    threading.Thread(target=srv.serve_forever, daemon=True, name="http").start()
    threading.Thread(target=analysis_loop, daemon=True, name="analyse").start()
    log.info("gardien prêt (port %d, %s)", PORT, "verrouillé" if St.lockdown else "ouvert")
    listen_loop()


if __name__ == "__main__":
    main()
