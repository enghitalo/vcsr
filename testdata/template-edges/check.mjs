// Browser check for testdata/template-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). The page must render exactly what the native mock renders
// (expected.html, asserted by src/edges_test.v), then react like it.
import { readFileSync } from 'node:fs';

const expected = readFileSync(new URL('./expected.html', import.meta.url), 'utf8').trim();

// nesting.txt: the elements, and then for each way down to one (`li div` is a <div> in an <li>)
// the elements that a browser does not leave there. vcsr has to refuse the same ones
// (tests/phase_01_template_parser_test.v).
const [elements, ...groups] = readFileSync(new URL('./nesting.txt', import.meta.url), 'utf8').trim().split('\n');

// notLeft asks the browser: it parses the element in its place, and looks if it is there.
export const notLeft = (page, elements, ways) => page.evaluate(([elements, ways]) => {
  const names = (n) => `${n.nodeName.toLowerCase()}(${[...(n instanceof HTMLTemplateElement ? n.content : n).childNodes].map(names)})`;
  return ways.map((way) => elements.filter((tag) => {
    const t = document.createElement('template');
    const path = way.split(' ');
    const start = path.map((e) => `<${e}>`).join(''), end = path.map((e) => `</${e}>`).reverse().join('');
    const e = document.createElement(tag);
    const hasEnd = e.outerHTML.includes('</'), isText = /^(script|style|xmp|iframe|noembed|noframes|textarea|title)$/.test(tag);
    t.innerHTML = start + `<${tag}>` + (hasEnd ? (isText ? '' : '<!---->') + `</${tag}>` : '') + end;
    const child = `${tag}(${hasEnd && !isText ? '#comment()' : ''})`;
    return names(t.content) !== `#document-fragment(${path.reduceRight((inner, e) => `${e.toLowerCase()}(${inner})`, child)})`;
  }));
}, [elements, ways]);

export default async (page, { ok }) => {
  const app = () => page.evaluate(() => document.querySelector('#app').innerHTML);
  const text = (sel) => page.textContent(`#app ${sel}`);

  const html = await app();
  ok(html === expected, 'renders exactly expected.html, as the native mock does'
    + (html === expected ? '' : `\n       got:      ${html}\n       expected: ${expected}`));

  const ns = (sel) => page.$eval(`#app ${sel}`, (e) => e.namespaceURI.split('/').pop());
  ok(await ns('.pic circle') === 'svg', 'a row inside <svg> is an SVG element');
  ok(await ns('.same > a') === 'svg' && await ns('.same + a') === 'xhtml' && await ns('.same desc b') === 'xhtml',
    'the same markup is an SVG row in <svg> and an HTML row outside it; <desc> holds HTML');
  const lang = () => page.$eval('#app .lang', (e) => e.value);
  ok(await lang() === 'pt', 'a bound <select> shows the value of an option that is a row');
  ok(await page.$eval('#app .deep', (e) => e.value) === 'pt', 'also when the option is deeper inside a row');
  ok(await ns('.ann p') === 'xhtml', 'a row in <annotation-xml encoding="text/html"> is HTML');
  ok(await page.$eval('#app .rows', (t) => t.rows.length) === 1, 'a <tr> row is a row of its table');

  await page.click('#app .toggle');
  await page.click('#app .add');
  const after = await app();
  ok(after.includes('<section class="if"><!----><button')
    && after.includes('<ul class="for"><li>a</li><li>b</li><li>c</li><!----></ul>'),
    '#16 #28: the @if row is gone, and the list has a row more');
  ok(after.includes('<p class="chain">a <u>no Ada</u><!----> z</p>')
    && after.includes('<table class="rows"><tbody><!----></tbody></table>')
    && after.includes('<linearGradient gradientUnits="userSpaceOnUse"></linearGradient><!----></svg>'),
    'each chain shows its @else row (the SVG one keeps the case of its names)');
  ok(await ns('.pic linearGradient') === 'svg', 'the @else row inside <svg> is an SVG element too');

  ok(await lang() === '' && after.includes('<p class="match"><u>i</u><!----></p>'),
    'without that option the select shows no other; `match` and `if` expressions are conditions');
  await page.click('#app .toggle');
  ok(await lang() === 'pt', 'the option comes back, and so does the value');
  await page.selectOption('#app .lang', 'en');
  await page.click('#app .toggle');
  ok(await lang() === 'en', 'an option picked by hand stays when another one goes');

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
    && await page.evaluate(() => document.querySelector('#app .for').innerHTML) === '<!---->',
    'a condition runs before the row it guards: items[0] never runs on an empty list');

  await page.focus('#app .short input');
  await page.keyboard.type('abc');
  ok(await page.evaluate(() => document.querySelector('#app .short').innerHTML) === '<!----><b>3</b>',
    'the input event that removes its own row still bubbles');
  await page.click('#app .add');
  await page.click('#app .swap button');
  ok(await page.evaluate(() => document.querySelector('#app .swap').innerHTML) === '<!---->',
    'a branch that stopped holding while the focused row left is not built');
  await page.click('#app .nested button');
  ok(await page.evaluate(() => document.querySelector('#app .nested').innerHTML) === '<div><!----></div><!---->',
    'a write made while another runs its effects waits for the conditions to act');
  await page.click('#app .outer button');
  ok(await page.evaluate(() => document.querySelector('#app .outer').innerHTML) === '<!---->',
    'an outer condition acts before the inner @if builds the row it guards');

  const wrong = [];
  for (let i = 0; i < groups.length; i += 2) {
    const ways = groups[i].split(', ');
    (await notLeft(page, elements.split(' '), ways)).forEach((tags, k) => {
      if (tags.join(' ') !== groups[i + 1].trim()) wrong.push(`${ways[k]}: ${tags.join(' ')}`);
    });
  }
  ok(wrong.length === 0 && groups.length > 40, `what a browser moves is what vcsr refuses${wrong.map((w) => `\n       ${w}`).join('')}`);
};
