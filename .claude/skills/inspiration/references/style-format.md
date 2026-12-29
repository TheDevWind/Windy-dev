# Style format, extraction and mixing

Every file this skill writes (per site and mixed) follows one format, so Claude can build a page from it in any later session (and AI Design PRO's `/use-style` and `/design-pro` load it like a built-in style). Same headings, same order, same tables. Model: `style-example-stripe.md` in this folder (a complete product UI style). Read it before writing the first file.

## The skeleton

```markdown
# <Name> Style

<One line: the whole vibe in a sentence.>

**Reference vibe:** <url(s), what kind of page, captured YYYY-MM-DD>
**Mixed from:** colors ← <slug>, typography ← <slug>, layout ← <slug>, shapes ← <slug>   (mixed style only)

---

## Core vibe          5-7 bold-led bullets: the signature moves someone would recognize
---
## Color              Role | Hex | CSS var (suggested) | Usage   table, then
### Dark variant      only if the site has one or the mix needs it
### Tailwind mapping (when no project tokens)   :root block + Tailwind | Value table
**Rule:** <where color goes and where it never goes>
---
## Typography
### Font stacks       Role | Stack, then one line on loading and the free substitute
### Scale             Level | Pattern (Tailwind classes with exact px)
### Weight & tracking
---
## Layout tokens      Token | Value, then page shell / hero / grid description, mobile notes
---
## Borders, radius & elevation   Element | Radius | Border | Shadow, then shadow tokens
---
## Component patterns  primary button, secondary button, nav, card, input, badge or pill, plus any signature piece
---
## Motion & effects
---
## Mode selection      Surface type | Background | Accent | Notes
---
## Anti-patterns       Avoid | Why
---
## Project overrides   If the repo defines `.agents/styles/<name>.md` or `<name>-theme.md`, prefer those tokens.
```

A per-site file can be shorter (100-200 lines); the mixed file is complete (200-300 lines). A `## Charts` section is optional: add it only when the source shows data.

CSS var prefix: two letters from the style name (`verdant-press` → `--vp-`). Hex in lowercase in code, any case in tables.

## From `styles.json` to each section

| JSON field | Goes to |
|------------|---------|
| `htmlBg`, `body.bg`, top `bgColors` | Canvas and surfaces. The biggest area is the canvas; the next ones are bands and cards. |
| `h1.color`, `body.color`, `p[].color`, `textColors` | Ink, body ink, muted ink, subtle ink (in that order of weight). |
| `borderColors` | Border, border strong. `#ffffff @0.08` means `rgba(255,255,255,.08)`: write it that way. |
| `buttons[]` with a filled `bg` (or a `pseudo` bg) | Primary. Its `pseudo` shadow like `0 4px 0` is a 3D ledge: keep it as a `box-shadow` in the button pattern. Other buttons are secondary. |
| saturated colors in `textColors` / `bgColors` | Accents and status colors. Ignore colors that only come from photos or illustrations. |
| `fonts`, `loadedFonts`, `h1..h3`, `p` | Font stacks and scale (family, size, weight, line height). |
| `ls` (letter spacing) | Tracking in `em` = ls ÷ font size (`-1.408px` on `64px` → `-0.022em`). |
| `transform: uppercase` | Note it in the scale and in Core vibe if it is a signature. |
| `fontSizes` | The real scale: body size = the most used size; the big ones are display levels. |
| `containerWidths`, `rootVars` (`--page-max-width`...) | Shell max width. |
| `sections` padding | Section rhythm (`py-[128px]` → round to Tailwind `py-32`). |
| `nav` | Height, fixed or not, blur (`backdrop-filter`), background. |
| `radii`, `cards[]`, `shadows` | Radius scale, card treatment, elevation tokens. |
| `transitions` | Motion durations and easings. Hover looks are not in the dump: mark them `(estimated)` unless seen. |
| `rootVars` | Design tokens when they look like the site's own (`--color-*`, `--radius-*`). Framework tokens (`--wp-*`, `--tw-*`, `--wpds-*`) are noise. |
| screenshots | Core vibe, layout (alignment, columns, hero composition, density, imagery), mobile behavior, Anti-patterns. |

Values are measured, so keep them. Round only to the closest clean step (15.5px → 16px). Anything you could not measure: `(estimated)`.

## Free fonts for paid fonts

Keep the real name first in the stack, then the free substitute, then a system fallback, and write one line: "<Real> is paid; <Free> on Google Fonts is the closest free match."

| Paid or custom font looks like | Free Google Font |
|--------------------------------|------------------|
| Söhne, Graphik, SF Pro, Inter Display | `Inter` |
| Neue Haas, Helvetica Now, Suisse, GT America, Founders Grotesk | `Inter Tight` or `Hanken Grotesk` |
| Circular, Gilroy, Cerebri, Product Sans | `Plus Jakarta Sans` or `DM Sans` |
| Rounded bold, friendly (Feather, Duolingo Sans, Gotham Rounded) | `Nunito` |
| Proxima Nova, Gotham, Montserrat-like | `Montserrat` |
| Futura, Avenir | `Jost`, `Nunito Sans` |
| Tiempos, Lyon, Publico, editorial text serif | `Newsreader` or `Source Serif 4` |
| Canela, GT Super, high-contrast display serif | `Cormorant Garamond` or `Playfair Display` |
| Condensed elegant serif | `Instrument Serif` |
| Caslon, transitional magazine serif | `Libre Caslon Text` / `Libre Caslon Display` |
| Berkeley Mono, SF Mono, Söhne Mono | `JetBrains Mono` or `Geist Mono` |

Unknown name: pick by shape (serif or sans, geometric or grotesk, rounded, condensed, contrast) from the screenshot.

## Mixing

1. **One source per part.** Colors (palette, light or dark, where the accent goes), typography (families, scale, weights, tracking, case), layout (shell width, columns, hero composition, section rhythm, density, nav), shapes (radius, borders, shadows, button treatment). Take what the user asked; a part they did not mention follows the closest owner: shapes go with layout unless the button treatment is a signature of the color source (a 3D ledge, a pill), then they go with colors.
2. **Light or dark** follows the colors source. A layout taken from a dark site keeps its structure, not its darkness.
3. **Contrast.** Body text 4.5:1 minimum, large text 3:1. Bright brand colors often fail as text on white: keep the bright shade for fills and buttons, add a darker shade of it for text and links.
4. **Fonts meet colors.** Check the typography still reads with the new palette (a thin serif on a saturated background needs size and weight). Adjust weight or size, not the font choice.
5. **One accent rule.** Write where the main color goes and where it never goes, so the mix stays calm.
6. **Re-derive, do not paste.** Rewrite each section for the mix (for example the hero pattern uses the layout source's composition with the typography source's h1 and the color source's button), so the file reads as one style.
7. **Conflicts.** If two choices really fight (a dense dashboard layout with a huge editorial type scale), ask one question with your suggestion first.

The mixed file's Anti-patterns include the traps of the mix itself (for example "the green as body text" or "the dark canvas of the layout source").
