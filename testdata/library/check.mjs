// Browser check for testdata/library, run by tools/browser-smoke/example.mjs (`make
// examples`). V's library gives the lines that it gives on this machine (lines.txt, which
// src/library_test.v asserts), and what it asks a system for comes from the page: the time,
// random numbers and the console. What a page does not have is an error, as is one in a
// handler, and the page goes on.
import { readFileSync } from 'node:fs';

export default async (page, { ok, errors }) => {
  const text = (sel) => page.textContent(`#app ${sel}`);
  const lines = readFileSync(new URL('./lines.txt', import.meta.url), 'utf8').trimEnd().split('\n');
  const names = await page.$$eval('#app dt', (all) => all.map((e) => e.textContent));
  const shown = await page.$$eval('#app dd', (all) => all.map((e) => e.textContent));
  const other = lines.flatMap((line, i) => (shown[i] === line ? [] : [`\n       ${names[i]}: ${shown[i]}`]));
  ok(shown.length === lines.length && other.length === 0, `${names.join(', ')} say what they say on this machine${other.join('')}`);
  const hash = await page.evaluate(async () => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode('vcsr')))]
    .map((b) => b.toString(16).padStart(2, '0')).join(''));
  ok(lines.some((line) => line.startsWith(hash)), 'and the hash is the one the browser gives');

  // the address, of an app with no routes
  await page.evaluate(() => { window.same = true; });
  await page.click('#app .find');
  await page.keyboard.type('a & b');
  const find = () => page.evaluate(() => `${document.activeElement.value} ${location.search}`);
  ok(await find() === 'a & b ?q=a%20%26%20b', `what is typed is in the address: ${await find()}`);
  await page.click('#app .other');
  await page.goBack();
  ok(await page.inputValue('#app .find') === 'a & b' && await page.evaluate(() => window.same), 'a link to the page with another query, and the way back, load nothing');

  // the time: when the page started, now, and how long it is between them, even if somebody
  // puts the clock of the machine an hour ahead meanwhile
  const hour = 3_600_000;
  const [origin, start] = await page.evaluate(() => [performance.timeOrigin, performance.timeOrigin + performance.now()]);
  const born = Number(await text('.born'));
  ok(born >= Math.floor(origin) && born <= start, `the page started at ${new Date(born).toISOString()}`);
  const said = [];
  page.on('console', (m) => said.push(`${m.type()} ${m.text()}`));
  await page.waitForTimeout(300);
  await page.evaluate((ms) => { const real = Date.now; Date.now = () => real() + ms; }, hour);
  await page.click('#app .tell');
  const end = await page.evaluate(() => performance.timeOrigin + performance.now());
  const now = Date.parse(`${(await text('.now')).replace(' ', 'T')}Z`) - hour, waited = Number(await text('.waited'));
  ok(now >= Math.floor(start) + 300 && now <= end, `an hour from now it is ${await text('.now')} in UTC`);
  ok(waited >= 300 && Math.abs(waited - (now - born)) < 50, `${waited} ms went by`);

  // the console: a line there for each line, however it was written
  ok(said.join('|') === `log [wasm] a line in three parts|log [wasm] and é|error [wasm] an error|log [wasm] a ${'very '.repeat(30)}long line|log [wasm] no end of line`,
    `the console says ${said.map((s) => s.slice(0, 40)).join(', ')} …`);
  ok(errors.splice(0).length === 1, 'an error of the program is one of the page');

  // what a page does not have
  await page.click('#app .write');
  ok((await text('.file')).startsWith('no file in "": '), `a file can't be written, and V hears so: ${await text('.file')}`);

  // an error in a handler
  await page.click('#app .fail');
  await page.waitForTimeout(50);
  const failed = errors.splice(0);
  ok(failed.some((e) => e.includes('index out of range')) && failed.at(-1).startsWith('pageerror: vcsr: wasm called proc_exit('), `a handler that fails says why: ${failed[0]}`);
  ok(await text('.now') === 'before', 'what it did before that is there');
  await page.click('#app .tell');
  ok((await text('.now')).startsWith('2') && Number(await text('.waited')) > waited, 'and the next one works');
  errors.splice(0);

  // random numbers: others each time the page starts, even if it takes the same time to
  await page.addInitScript(() => { performance.now = () => 42; });
  const ids = () => page.$$eval('#app .ids b', (all) => all.map((e) => Number(e.textContent)));
  const seen = [], tokens = new Set();
  for (let i = 0; i < 5; i++) {
    seen.push(...await ids());
    tokens.add(await text('.token'));
    await page.reload();
    await page.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted');
  }
  ok(tokens.size === 5 && [...tokens].every((t) => /^[0-9a-f]{600}$/.test(t) && !/(00){8}/.test(t)), `also 300 bytes for a secret: ${[...tokens][0].slice(0, 16)} …`);
  ok(seen.length === 20 && seen.every((n) => n >= 0 && n < 1_000_000) && new Set(seen).size >= 18, `random numbers: ${seen.slice(0, 8).join(' ')} …`);
};
