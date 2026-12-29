# Linear Style

Dark, quiet product software: near-black canvas, hairline borders, one grotesk at medium weights, pale pill buttons.

**Reference vibe:** https://linear.app, product marketing home with a large live app mockup, captured 2026-12-29 (desktop 1440, mobile 390).

---

## Core vibe

- **Near-black, never pure black.** Canvas `#08090a`, panels a hair lighter (`#0f1011`, `#101112`), so depth comes from value steps, not shadows.
- **Hairlines everywhere.** Borders are white at 8 % (`rgba(255,255,255,.08)`), sometimes 2-6 %. No heavy outlines.
- **One grotesk, medium weights.** Inter Variable at 400 / 510 / 590, never bold 700. Tight negative tracking on headings.
- **Pale pill as the main action.** The primary button is a light grey pill (`#e5e5e6`) with dark text, not a colored button. The secondary is a translucent dark pill.
- **Muted grey text does most of the work.** `#8a8f98` is the most used text color; white `#f7f8f8` is kept for titles and key values.
- **Color only as signal.** Saturated tones (blue, red, green, orange, yellow, indigo, teal) appear only as small status dots and icons.
- **Fast, short transitions.** 100-160 ms, color and background only, a soft ease-out curve.

---

## Color

| Role | Hex | CSS var (suggested) | Usage |
|------|-----|---------------------|-------|
| Canvas | `#08090A` | `--li-bg` | Page background |
| Surface | `#0F1011` | `--li-surface` | Cards, app panels |
| Surface 2 | `#131415` | `--li-surface-2` | Raised rows, hovered items |
| Overlay | `rgba(255,255,255,.05)` | `--li-overlay` | Secondary buttons, chips, icon buttons |
| Ink | `#F7F8F8` | `--li-fg` | Headings, key values |
| Body ink | `#D0D6E0` | `--li-body` | Small headings, secondary text |
| Muted ink | `#8A8F98` | `--li-muted` | Body copy, nav links, labels |
| Subtle ink | `#62666D` | `--li-subtle` | Metadata, disabled |
| Border | `rgba(255,255,255,.08)` | `--li-border` | Cards, header, dividers |
| Border solid | `#23252A` | `--li-border-solid` | Inputs, separators on solid fills |
| Primary fill | `#E5E5E6` | `--li-primary` | Primary pill button |
| Primary ink | `#08090A` | `--li-primary-fg` | Text on the primary pill |
| Indigo | `#5E6AD2` | `--li-indigo` | Brand accent, focus (sparingly) |
| Link accent | `#828FFF` | `--li-link` | Accent text in the logo row |
| Blue | `#4EA7FC` | `--li-blue` | Status |
| Green | `#27A644` | `--li-green` | Status, done |
| Red | `#EB5757` | `--li-red` | Status, error |
| Orange | `#FC7840` | `--li-orange` | Status |
| Yellow | `#F0BF00` | `--li-yellow` | Status, favorites star |
| Teal | `#00B8CC` | `--li-teal` | Status |

(The top announcement bar is white `#ffffff` with `#282a30` text: a one-off band, not the page canvas.)

**Rule:** The page is greys. The light pill is the only bright thing. Saturated colors are 8-16 px dots and icons, never surfaces or body text.

---

## Typography

### Font stacks

| Role | Stack |
|------|-------|
| Sans (everything) | `'Inter Variable', 'SF Pro Display', -apple-system, system-ui, sans-serif` |
| Mono | `'Berkeley Mono', ui-monospace, 'SF Mono', monospace` |

Inter is free on Google Fonts (use the variable version for 510 / 590). Berkeley Mono is paid; `JetBrains Mono` or `Geist Mono` is the closest free match.

### Scale

| Level | Pattern |
|-------|---------|
| Display h1 | 44px / 44px, weight 590, tracking -0.01em |
| h2 | 32px / 40px, weight 590, tracking -0.005em |
| h3 | 24px / 32px, weight 590 |
| Feature title | 15px / 24px, weight 510, tracking -0.011em, `#d0d6e0` |
| Lead | 18px / 28px, weight 400, muted |
| Body | 15px / 24px, weight 400 (the most used size) |
| Small / nav | 13px / 19.5px, weight 400-510 |
| Micro | 12px, weight 510, uppercase labels with wide tracking |

### Weight & tracking

400 body, 510 labels and buttons, 590 headings. Headings get slight negative tracking (-0.005 to -0.01em). No 700.

---

## Layout tokens

| Token | Value |
|-------|-------|
| Shell max width | 1344px (+ 46px outer padding) |
| Content width | 1024px pages, 624px prose |
| Page inset | 32px (24px inline on small screens) |
| Header height | 72px, sticky, blur 20px |
| Section rhythm | 128px top and bottom |
| Tap size | 44px minimum |

Hero: left-aligned two-line headline, two pills under it, a small "New" pill on the right, then a full-width app mockup in a bordered panel. Logo strip in one row. Mobile: same order, one column, the mockup cropped.

---

## Borders, radius & elevation

| Element | Radius | Border | Shadow |
|---------|--------|--------|--------|
| Buttons, nav links, chips | 9999px | none or 1px same color | soft stacked drop (below) |
| Icon buttons, small controls | 6-8px | none | none |
| Cards / app panel | 12px | 1px `rgba(255,255,255,.08)` | none; faint radial highlight at top-left |
| Large frames | 20px | 1px white at 2-4 % | none |
| Tags | 4-6px | none | none |

Radius scale: 4, 6, 8, 12, 16, 24, 32, pill.
Shadow tokens: secondary pill `inset 0 0 0 1px rgba(255,255,255,.03), inset 0 1px 0 rgba(255,255,255,.04), 0 0 0 1px rgba(0,0,0,.6), 0 4px 4px rgba(0,0,0,.1)`; floating chip `0 0 0 1px rgba(255,255,255,.14), 0 .5px 1px 1px rgba(0,0,0,.3)`.

---

## Component patterns

- **Primary button:** pill, `#e5e5e6` fill, `#08090a` text, 15px / 510, 40px tall, 16px side padding (13px, 32px tall in the nav).
- **Secondary button:** pill, `rgba(255,255,255,.05)` fill, white text, the inset hairline shadow.
- **Nav:** sticky, 72px, translucent dark gradient with 20px blur, 1px bottom hairline; links 13px muted grey pills, the primary pill on the right.
- **Card:** `#0f1011`, 12px radius, 1px hairline, `radial-gradient(300px at 0 0, rgba(255,255,255,.03), transparent)`.
- **Tab / segmented:** small 6px-radius chips on `rgba(255,255,255,.05)`; the active one a bit lighter.
- **Status pill:** 12px text, small colored dot or icon, no fill color.

---

## Motion & effects

- Color, background and box-shadow transitions of 100-160 ms, `cubic-bezier(0.25, 0.46, 0.45, 0.94)`.
- Header blur 20px. Hover states: one step lighter background (estimated).
- No bounce, no big decorative motion on the page itself.

---

## Mode selection

| Surface type | Background | Accent | Notes |
|--------------|------------|--------|-------|
| Marketing / app | `#08090a` | pale pill | Default, dark only |
| Announcement band | `#ffffff` | dark text | One-off top bar |

---

## Anti-patterns

| Avoid | Why |
|-------|-----|
| Pure black `#000` canvas | Linear sits on a warm-neutral near-black with value steps |
| Bold 700 headings | The look relies on 510 / 590 |
| Colored primary buttons | The primary is a pale grey pill |
| Thick borders or big drop shadows | Depth comes from hairlines and surface steps |
| Color as backgrounds | Saturated tones are status signals only |

---

## Project overrides

If the repo defines `.agents/styles/linear.md` or `linear-theme.md`, prefer those tokens.
