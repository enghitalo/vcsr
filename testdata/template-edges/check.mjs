// Browser check for testdata/template-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). The page must render exactly what the native mock renders
// (expected.html, asserted by src/edges_test.v), then react like it.
import { readFileSync } from 'node:fs';

const expected = readFileSync(new URL('./expected.html', import.meta.url), 'utf8').trim();

export default async (page, { ok }) => {
  const app = () => page.evaluate(() => document.querySelector('#app').innerHTML);
  const text = (sel) => page.textContent(`#app ${sel}`);

  const html = await app();
  ok(html === expected, 'renders exactly expected.html, as the native mock does'
    + (html === expected ? '' : `\n       got:      ${html}\n       expected: ${expected}`));

  const ns = (sel) => page.$eval(`#app ${sel}`, (e) => e.namespaceURI.split('/').pop());
  ok(await ns('.pic circle') === 'svg', 'a row inside <svg> is an SVG element');
  ok(await page.$eval('#app .rows', (t) => t.rows.length) === 1, 'a <tr> row is a row of its table');

  await page.click('#app .toggle');
  await page.click('#app .add');
  const after = await app();
  ok(after.includes('<section class="if"><!----><button') && after.includes('<ul class="for"><!--@for 3--></ul>'),
    '#16 #28: the @if row is gone, and the @for anchor follows its signal');
  ok(after.includes('<p class="chain">a <u>no Ada</u><!----> z</p>')
    && after.includes('<table class="rows"><tbody><!----></tbody></table>')
    && after.includes('<linearGradient gradientUnits="userSpaceOnUse"></linearGradient><!----></svg>'),
    'each chain shows its @else row (the SVG one keeps the case of its names)');
  ok(await ns('.pic linearGradient') === 'svg', 'the @else row inside <svg> is an SVG element too');

  await page.fill('#app .first', 'Margaret');
  await page.fill('#app .last', 'Ham');
  ok(await text('.who') === 'Hello, Margaret Ham!', '#17: two @bind inputs keep their own strings');

  await page.click('#app .greet');
  ok(await text('.msg') === 'Hi Margaret!', '#24: ${first} in a handler reads the signal');

  ok(await page.$eval('#app .ta', (e) => e.value) === 'x := 1', '#27: the textarea value has no leading newline');
  ok(await text('.ent') === await text('.ent-static'), '#21: references in a text slot read like static text');

  // second review of #15
  ok(await page.$eval('#app .caps', (e) => getComputedStyle(e).color) === 'rgb(0, 128, 128)',
    'an interpolated <style> body applies; HTML in capitals is HTML');
  ok(await page.$eval('#app .ta2', (e) => e.value) === 'Dear Margaret,<br>thanks', 'a <textarea> body is text, interpolated');
  await page.fill('#app .typed', 'abc');
  ok(await text('.log') === 'typed abc', '@bind writes the value before @input runs');
  await page.click('#app .go');
  ok(await text('.msg') === '/about/Margaret', "a keyword-named method; ${first.get()} isn't read twice");
  ok(await page.$eval('#app .bom', (e) => e.textContent.codePointAt(0)) === 0xFEFF, 'a text slot keeps a leading U+FEFF');

  // roadmap 4: `first` was written above, so the @if read both its signals again
  await page.click('#app .clear');
  ok(await page.evaluate(() => document.querySelector('#app .guard').innerHTML) === '<!---->'
    && await page.evaluate(() => document.querySelector('#app .for').innerHTML) === '<!--@for 0-->',
    'a condition runs before the row it guards: items[0] never runs on an empty list');
};
