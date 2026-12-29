# The preview page

One self-contained HTML file at `<brain>/inspiration/styles/<style-name>.html`, so the user sees the style before it is saved. It is a sample page dressed in the style, not a copy of any source site.

## Rules

- Follow the style file only: its CSS variables, fonts, scale, layout tokens, components. If the preview needs a value the file does not have, add it to the file, so file and preview never disagree.
- Fonts from Google Fonts (`<link>`), the free substitutes from the style. No other external files, no JavaScript frameworks. Plain CSS with the `:root` variables of the style.
- Content in the user's language, about their business when you know it (a coach, a bakery, a SaaS...), else a neutral sample product. Never the source sites' logos, text, photos or brand names. Placeholder images: a flat block in a style color, or a simple CSS shape.
- Responsive: no horizontal scroll at 390px, body text at least 14px on mobile (small uppercase labels may be 12px), tap targets at least 44px. When a row stacks on mobile (`flex-direction: column`), reset `flex: 1` children to `flex: none; width: 100%`, or inputs collapse to a thin line.

## Sections, in this order

1. **Nav** as the style describes it (height, fixed or not, blur, CTA).
2. **Hero** with the style's composition: eyebrow if any, h1, lead, primary and secondary button, the visual block.
3. **Three cards or features** with the card treatment.
4. **A form row**: one input and the primary button (focus ring visible).
5. **Type scale**: each level of the scale with its name, size and font.
6. **Palette**: one swatch per color role, with the role name and hex.
7. **A short footer** with the style's name and "Mixed from: …" in small text.

## Check before showing

Screenshot the page at 1440 and 390 wide with the browser tool and look at both: fonts loaded (not a fallback), nothing overflowing, buttons readable, the three sources recognizable. Fix, then open it for the user.

- Measure, don't only eyeball: `document.documentElement.scrollWidth` must equal the viewport width, and `[...document.fonts].filter(f => f.status === "loaded")` must list the style's fonts.
- A full-page mobile screenshot shrinks too much to judge. Also look at the first two mobile screens alone (clip `390 x 1688`), where inputs, buttons and the hero live.
