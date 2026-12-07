/*
  Kill switch du Casino (ESP32, Wi-Fi, utilisable de n'importe où).

  1. On tape une des deux combinaisons secrètes sur le bouton (voir config.h) :
       PATTERN_LOCK : page noire pour tout le monde sauf le propriétaire, le serveur reste allumé ;
       PATTERN_OFF  : pareil, puis le Raspberry Pi s'éteint.
  2. La LED clignote vite pendant 3 secondes : un appui pendant ce temps ANNULE.
  3. L'ESP32 demande un défi au serveur (HTTPS), le signe (HMAC-SHA256 avec le secret partagé) et l'envoie.

  LED : allumée fixe 3 s = ordre accepté ; 5 clignotements lents = échec ; 2 clignotements courts = mauvaise combinaison.
  Carte : n'importe quel ESP32 (core Arduino-ESP32 2.x ou 3.x). Aucune bibliothèque à installer.
*/
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include "mbedtls/md.h"
#include "config.h"
#include "certificats.h"

const unsigned long T_SHORT_MAX = 400, T_LONG_MIN = 800, T_LONG_MAX = 3000, T_SEQ_GAP = 1500, T_ARM = 3000;
String seq;                       // appuis en cours, ex. "CCL"
unsigned long downAt = 0, upAt = 0;
bool wasDown = false;
int wrong = 0;
unsigned long lockedUntil = 0;

void led(bool on) { digitalWrite(LED_PIN, on ? HIGH : LOW); }
void blink(int n, int ms) { for (int i = 0; i < n; i++) { led(true); delay(ms); led(false); delay(ms); } }
bool pressed() { return digitalRead(BTN_PIN) == LOW; }

bool tryWifi(const char *ssid, const char *pass) {
  if (!ssid[0]) return false;
  WiFi.begin(ssid, pass);
  for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) delay(250);
  return WiFi.status() == WL_CONNECTED;
}

void wifiUp() {
  if (WiFi.status() == WL_CONNECTED) return;
  WiFi.mode(WIFI_STA);
  if (!tryWifi(WIFI_SSID, WIFI_PASSWORD)) tryWifi(WIFI2_SSID, WIFI2_PASSWORD);
}

String hmacHex(const String &msg) {
  uint8_t out[32];
  const mbedtls_md_info_t *info = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  mbedtls_md_hmac(info, (const uint8_t *)KILL_SECRET, strlen(KILL_SECRET), (const uint8_t *)msg.c_str(), msg.length(), out);
  char hex[65];
  for (int i = 0; i < 32; i++) sprintf(hex + i * 2, "%02x", out[i]);
  return String(hex);
}

bool sendKill(const char *mode) {
  wifiUp();
  if (WiFi.status() != WL_CONNECTED) { Serial.println("Wi-Fi indisponible"); return false; }
  WiFiClientSecure tls;
  tls.setCACert(ROOT_CA);           // on vérifie que c'est bien ton serveur
  HTTPClient http;
  http.setTimeout(8000);
  http.begin(tls, String(SERVER_URL) + "/kill/challenge");
  int code = http.GET();
  String nonce = http.getString();
  http.end();
  nonce.trim();
  if (code != 200 || nonce.length() < 16) { Serial.printf("Défi refusé (%d)\n", code); return false; }

  String sig = hmacHex(String("casino-kill:") + mode + ":" + nonce);
  String body = String("{\"nonce\":\"") + nonce + "\",\"sig\":\"" + sig + "\",\"mode\":\"" + mode + "\"}";
  http.begin(tls, String(SERVER_URL) + "/kill");
  http.addHeader("Content-Type", "application/json");
  code = http.POST(body);
  http.end();
  Serial.printf("Ordre « %s » envoyé : réponse %d\n", mode, code);
  return code == 200;
}

// 3 secondes pour changer d'avis : un appui annule
bool armAndWait() {
  while (pressed()) delay(10);
  unsigned long t0 = millis();
  while (millis() - t0 < T_ARM) {
    led(((millis() - t0) / 100) % 2);
    if (pressed()) { led(false); Serial.println("Annulé"); while (pressed()) delay(10); delay(300); return false; }
    delay(10);
  }
  led(false);
  return true;
}

void onSequence() {
  Serial.printf("Combinaison saisie : %s\n", seq.c_str());
  const char *mode = seq == PATTERN_LOCK ? "verrou" : seq == PATTERN_OFF ? "extinction" : nullptr;
  if (!mode) {
    if (++wrong >= 5) { lockedUntil = millis() + 60000; wrong = 0; Serial.println("Trop d'erreurs : bouton ignoré 1 minute"); }
    blink(2, 120);
    return;
  }
  wrong = 0;
  if (!armAndWait()) return;
  for (int attempt = 0; attempt < 3; attempt++) {
    if (sendKill(mode)) { led(true); delay(3000); led(false); return; }
    delay(1500);
  }
  blink(5, 400);
}

void setup() {
  Serial.begin(115200);
  pinMode(BTN_PIN, INPUT_PULLUP);
  pinMode(LED_PIN, OUTPUT);
  led(false);
  Serial.println();
  Serial.println("Kill switch du Casino");
  wifiUp();
  Serial.println(WiFi.status() == WL_CONNECTED ? "Wi-Fi connecté : " + WiFi.localIP().toString() : String("Wi-Fi pas encore connecté"));
}

void loop() {
  unsigned long now = millis();
  if (now < lockedUntil) { delay(50); return; }
  bool down = pressed();
  if (down && !wasDown && now - upAt > 30) downAt = now;                  // début d'appui (anti-rebond)
  if (!down && wasDown && now - downAt > 30) {                           // fin d'appui
    unsigned long d = now - downAt;
    seq += d < T_SHORT_MAX ? "C" : (d >= T_LONG_MIN && d <= T_LONG_MAX) ? "L" : "?";
    upAt = now;
    if (seq.length() > 12) seq = "";
  }
  wasDown = down;
  if (!down && seq.length() && now - upAt > T_SEQ_GAP) { onSequence(); seq = ""; }
  static unsigned long lastWifi = 0;
  if (now - lastWifi > 30000) { lastWifi = now; wifiUp(); }
  delay(5);
}
