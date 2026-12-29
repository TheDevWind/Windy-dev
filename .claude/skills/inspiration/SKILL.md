---
name: inspiration
description: Turn 1 to 5 websites or screenshots the user likes into their own custom style. Browses each site, takes desktop and mobile screenshots, reads the real colors, fonts, sizes, radius and shadows, writes one style file per site, then mixes them into one personal style (colors of one, typography of another, layout of a third) saved in the user's brain, ready to build a page with. Also builds a page in a style it saved ("construis ma page avec le style <name>"). Use for /inspiration, "j'aime ce site", "inspire-toi de", "prends le style de", "je veux un site comme", "extract the style of", "copy the look of", "mix these sites", or when the user shares site links or design screenshots (Pinterest, Dribbble) as a reference.
argument-hint: "[1-5 URLs or images] [what you like in each]"
user-invocable: true
---

A site made from nowhere looks like nowhere. This skill starts from real sites the user loves, reads their style for real, and mixes it into one style that is theirs.

Talk to the user in their language, short, no jargon: say "les couleurs", "la police", "la mise en page", never CSS words. One question at a time, only when the answer changes the result.

## 1. Collect the references

- Take 1 to 5 URLs or images from `$ARGUMENTS` or the message. More than 5: ask which 5 matter most.
- Note what they like in each ("les couleurs de A, la typo de B, la mise en page de C"). If they said nothing, ask once: "Qu'est-ce que tu aimes dans chacun : les couleurs, la police, la mise en page, l'ambiance ?" With a single site, take everything from it.

## 2. Find where to save

The brain folder, first match wins:
1. The path in the `## Brain` section of `~/.agents/AGENTS.md` or `~/.claude/CLAUDE.md` (the line "My brain is `<path>`").
2. `~/brain` if it exists.
3. Otherwise ask once where their brain is. No answer or no brain: use `inspiration/` in the current project.

Everything goes in `<brain>/inspiration/`:
- `sites/<site-slug>/`: `desktop.png`, `mobile.png`, `styles.json` (raw dump), `style.md` (that site's style). The slug is the domain without `www.` and the extension (`linear.app` → `linear`), or a short name for an image (`pinterest-cafe`).
- `styles/<style-name>.md`: the mixed style. `styles/<style-name>.html`: its preview.

If `sites/<slug>/style.md` already exists from an earlier run, reuse it unless the user asks to capture it again.

## 3. Capture each site

Open `references/browse.md` and use the first browser tool this session has: the `dev-browser` CLI, the Claude in Chrome tools, the Claude desktop app's built-in browser, a Playwright MCP. None: ask the user to paste screenshots (desktop and phone) and go to step 4 with images.

For each URL: desktop at 1440 wide and mobile at 390 wide, the first 3 screens (full page if short); decline the cookie banner; run `references/extract-styles.js` in the page at 1440 wide; save the screenshots and the JSON in `sites/<slug>/`. Then look at both screenshots yourself: the JSON gives exact values, the screenshots give the vibe and the layout.

Hard rules: never sign in, never fill a form, never solve a captcha or a "verify you are human" page, never accept cookies (decline or close). A site that blocks the browser: tell the user, ask for 2 or 3 screenshots of it, and treat them as images.

## 4. Write one style file per site

Write `sites/<slug>/style.md` in the exact style format of `references/style-format.md` (it maps the JSON to each section and lists free Google Fonts for paid fonts).

From an image instead of a URL: extract what can be seen (palette, type mood, layout, shapes, density) and mark every guess with `(estimated)`: exact fonts become "closest free match", hover states and animations are unknown. Say so to the user in one line.

## 5. Mix into one style

Follow "Mixing" in `references/style-format.md`: each part has one source (colors, typography, layout, shapes), clashes are fixed (light or dark, contrast, fonts that fit the colors), and the result reads as one coherent style, not a collage. When two choices really conflict and the user did not say, ask one question with your suggestion.

Propose a short name (two words, kebab-case, not a brand name); the user can rename it.

## 6. Preview, then save

Build `styles/<style-name>.html` following `references/preview.md`. Check it yourself in desktop (1440) and mobile (390) with the same browser tool; fix anything broken before showing it. Open it for the user (`open` on Mac, `start` on Windows, `xdg-open` on Linux) and ask: "Ça te plaît ? Je l'enregistre ou on change quelque chose ?"

Change what they ask, one round at a time. On a yes, write `styles/<style-name>.md` (same format, with the `**Mixed from:**` line) and keep the per-site files.

## 7. Close

Tell the user, in their language, in 4 lines max:
- where the style is saved (`<brain>/inspiration/styles/<style-name>.md`);
- how to use it: « Ouvre ton projet et dis : Construis ma page avec le style <style-name> » (it works in any folder, in a new session);
- one line: « Dans AI Design PRO, `/use-style <style-name>` et `/design-pro` le chargent directement. »

## Build a page with a saved style

When the user asks to build, redo or dress a page "avec le style <name>" (or `site:<slug>` for a single captured site):
1. Find the brain as in step 2, then the file: `<brain>/inspiration/styles/<name>.md`, else `<brain>/inspiration/sites/<name>/style.md`. Not found: list the styles in `<brain>/inspiration/styles/` and ask which one.
2. Read the whole file before writing any code. It is the law of the page: its colors, fonts, scale, spacing, radius, shadows, component patterns, motion and anti-patterns. Its preview `<name>.html` shows how it looks.
3. Build with the project's stack (Tailwind and shadcn/ui when the project has them: put the colors and fonts in the theme tokens, never as inline values). Use the user's real words; ask for them if there are none, never lorem ipsum.
4. Check the result with screenshots at 1440 and 390 wide with the browser tool of step 3, compare it to the style file and its preview, fix what drifts, then show it.

## Never

- Copy logos, illustrations, photos or text from a site. Only the style is taken: colors, type, spacing, shapes.
- Name the style after the brand or present the result as that brand's site.
- Invent exact values for a site you could read: use the computed values, round only to the nearest clean step.
