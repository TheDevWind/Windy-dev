# Browsing and capture

Use the first tool the session has. Same result for all: per site, `desktop.png` (1440 wide, first 3 screens), `mobile.png` (390 wide, first 3 screens), `styles.json` (the output of `extract-styles.js` at 1440 wide), saved in `<brain>/inspiration/sites/<slug>/`.

Before capturing, every tool: wait for the page to settle, decline the cookie banner, scroll down 3 screens slowly then back to the top (lazy images and scroll animations load), then capture. Blank areas from scroll animations are normal; the JSON stays the source of truth for values.

Blocked page: if `styles.json` has `"blocked": true` or the screenshot shows "Just a moment", "Verify you are human" or "Access denied", stop for that site. Never click the check, never retry with tricks. Ask the user for screenshots instead.

## 1. dev-browser CLI (Chrome AI)

Use its own browser name so other work on the same machine is not disturbed, `--headless` for public sites, and a long timeout (the default 30s is too short). The script runs in a sandbox (no `require`, `fs`, `fetch`): the extraction function is inlined with `cat`, and files can only be written to `~/.dev-browser/tmp/`. Copy them to the brain after.

```bash
SKILL=<this skill folder>; URL="https://linear.app"; SLUG="linear"
{ printf 'const url = "%s", slug = "%s";\nconst extract = ' "$URL" "$SLUG"; cat "$SKILL/references/extract-styles.js"; cat <<'JS'
;
const page = await browser.getPage("insp-" + slug);
const decline = async () => {
  for (const name of [/^(reject|decline|refuse|deny)( all)?$/i, /tout refuser|refuser|only (necessary|essential)|necessary only|continuer sans accepter/i]) {
    const b = page.getByRole("button", { name }).first();
    if (await b.isVisible().catch(() => false)) { await b.click().catch(() => {}); await page.waitForTimeout(500); return; }
  }
};
for (const [label, w, h] of [["desktop", 1440, 900], ["mobile", 390, 844]]) {
  await page.setViewportSize({ width: w, height: h });
  await page.goto(url, { waitUntil: "domcontentloaded", timeout: 45000 });
  await page.waitForLoadState("networkidle", { timeout: 12000 }).catch(() => {});
  await page.waitForTimeout(1500);
  await decline();
  for (let y = 0; y < h * 3; y += h / 2) { await page.evaluate((y) => window.scrollTo(0, y), y); await page.waitForTimeout(250); }
  await page.evaluate(() => window.scrollTo(0, 0)); await page.waitForTimeout(800);
  const full = await page.evaluate(() => document.documentElement.scrollHeight);
  const shot = await page.screenshot({ fullPage: true, clip: { x: 0, y: 0, width: w, height: Math.min(full, h * 3) } });
  console.log(await saveScreenshot(shot, `${slug}-${label}.png`));
  if (label === "desktop") console.log(await writeFile(`${slug}-styles.json`, JSON.stringify(await page.evaluate(extract), null, 1)));
}
JS
} | dev-browser --browser inspiration --headless --timeout 120

T=~/.dev-browser/tmp; D="$BRAIN/inspiration/sites/$SLUG"
if grep -q '"blocked": false' "$T/$SLUG-styles.json"; then
  mkdir -p "$D" && cp "$T/$SLUG-desktop.png" "$D/desktop.png" && cp "$T/$SLUG-mobile.png" "$D/mobile.png" && cp "$T/$SLUG-styles.json" "$D/styles.json"
else echo "BLOCKED: $URL shows a bot check. Ask the user for screenshots."; fi
```

Several sites: run them one after the other, or in parallel with a different `--browser` name each. A site that fails with a timeout: run it again once alone.

The preview check works the same way: `await page.goto("file:///<brain>/inspiration/styles/<name>.html")`, screenshot at 1440 and 390.

## 2. Claude in Chrome

Navigate to the URL in a new tab, resize the window to 1440 wide, decline the banner, scroll. Screenshots only show the visible screen: take the first 3 screens one by one. Run the extraction with the JavaScript tool as `(<content of extract-styles.js>)()` and save the returned JSON as `styles.json`. Resize to 390 wide (or use the device toolbar) for the mobile screens. If the tool cannot write image files to disk, keep the JSON and write `Screenshots: viewed in the browser, not saved` at the top of `style.md`.

## 3. Claude desktop app built-in browser

Same steps as Claude in Chrome with the app's browser tools: open, set the width, decline, scroll, screenshot, run the script, save what it lets you save.

## 4. Playwright MCP

`browser_navigate` to the URL, `browser_resize` to 1440×900, decline the banner with `browser_click`, `browser_evaluate` with the content of `extract-styles.js` as the function (save the result as `styles.json`), `browser_take_screenshot` with `fullPage: true` and a filename, then `browser_resize` to 390×844 and screenshot again. Move the files to the brain folder.

## 5. No browser

Ask the user, in their language: "Je n'ai pas de navigateur ici. Envoie-moi 2 ou 3 captures de chaque site : une sur ordinateur, une sur téléphone." Then follow the image path in `SKILL.md`.
