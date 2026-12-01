import { chromium, webkit } from "playwright";
import fs from "node:fs/promises";
import path from "node:path";

const BASE = "https://eisencode.waivy.dev";
const OUT = "screenshots/web";
const PAGES = ["/", "/pricing", "/docs", "/provider", "/cli", "/login", "/playground", "/dashboard"];
const results = [];

await fs.mkdir(OUT, { recursive: true });

const slug = (p) => (p === "/" ? "home" : p.replace(/^\/+/, "").replace(/[/?=&]+/g, "-"));

async function run(browserName, type, viewport, opts = {}) {
  const browser = await type.launch();
  const context = await browser.newContext({
    viewport,
    deviceScaleFactor: opts.dsf ?? 1,
    isMobile: !!opts.mobile,
    hasTouch: !!opts.mobile,
  });
  const page = await context.newPage();

  for (const p of PAGES) {
    if (opts.pages && !opts.pages.includes(p)) continue;
    const errors = [];
    const onConsole = (m) => { if (m.type() === "error") errors.push(m.text()); };
    const onPageError = (e) => errors.push(String(e));
    page.on("console", onConsole);
    page.on("pageerror", onPageError);

    let status = null;
    let title = "";
    let finalUrl = "";
    let file = null;

    try {
      const res = await page.goto(BASE + p, { waitUntil: "load", timeout: 60000 });
      status = res ? res.status() : null;
      await page.waitForTimeout(1800);
      title = await page.title();
      finalUrl = page.url();
      file = `${browserName}-${slug(p)}.png`;
      await page.screenshot({ path: path.join(OUT, file), fullPage: true });
      console.log(`OK   ${browserName} ${p} -> ${file} (${status})`);
    } catch (e) {
      console.log(`FAIL ${browserName} ${p}: ${e.message}`);
    } finally {
      page.off("console", onConsole);
      page.off("pageerror", onPageError);
    }

    results.push({ browser: browserName, page: p, status, title, finalUrl, file, errors: errors.slice(-8) });
  }

  if (opts.themeTest) {
    try {
      await page.goto(BASE + "/", { waitUntil: "load", timeout: 60000 });
      await page.waitForTimeout(1200);
      const before = await page.evaluate(() => document.documentElement.dataset.theme || "");
      await page.locator('button[aria-label="Toggle light and dark mode"]').click({ timeout: 5000 });
      await page.waitForTimeout(900);
      const after = await page.evaluate(() => document.documentElement.dataset.theme || "");
      const file = `${browserName}-home-theme-${after || "toggled"}.png`;
      await page.screenshot({ path: path.join(OUT, file), fullPage: true });
      results.push({ browser: browserName, page: "/", test: "theme-toggle", before, after, file });
      console.log(`THEME ${browserName}: ${before} -> ${after} (${file})`);
    } catch (e) {
      results.push({ browser: browserName, test: "theme-toggle", error: String(e) });
      console.log(`THEME FAIL ${browserName}: ${e.message}`);
    }
  }

  await browser.close();
}

await run("chromium-desktop", chromium, { width: 1440, height: 900 }, { themeTest: true });
await run("chromium-mobile", chromium, { width: 390, height: 844 }, {
  dsf: 2,
  mobile: true,
  pages: ["/", "/pricing", "/provider", "/login", "/playground"],
});
await run("webkit-desktop", webkit, { width: 1440, height: 900 }, {
  pages: ["/", "/pricing", "/docs", "/provider", "/login"],
});

await fs.writeFile(
  path.join(OUT, "report.json"),
  JSON.stringify({ base: BASE, generated: new Date().toISOString(), results }, null, 2),
);
console.log(`done: ${results.length} entries`);
