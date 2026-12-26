// launch.mjs — the one place the smoke scripts pick and launch a browser.
//
// Prefers an installed Chrome/Chromium (so `npm ci` is all the setup needed),
// honoring CHROME_BIN; falls back to Playwright's bundled browser, which needs
// `npx playwright install chromium`.
import { existsSync } from 'node:fs';
import { chromium } from 'playwright';

export function chromePath() {
  if (process.env.CHROME_BIN && existsSync(process.env.CHROME_BIN)) return process.env.CHROME_BIN;
  for (const p of ['/usr/bin/google-chrome-stable', '/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'])
    if (existsSync(p)) return p;
  return null;
}

export function launchChrome() {
  const exe = chromePath();
  // a page that still scrolls (the space bar does it) would move what the next step clicks
  const still = '--disable-smooth-scrolling';
  // the Chrome of a user leaves out the addresses that come too fast, and Playwright turns that off
  const ignoreDefaultArgs = ['--disable-ipc-flooding-protection'];
  return chromium.launch(exe
    ? { executablePath: exe, headless: true, ignoreDefaultArgs, args: ['--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage', still] }
    : { headless: true, ignoreDefaultArgs, args: [still] });
}
