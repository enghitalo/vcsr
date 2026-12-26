// Browser check for testdata/component-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). A user does the steps of steps.txt, and after each the page must be
// exactly what the native mock shows (renders.txt, asserted by src/page_test.v). Then
// what only a browser has: elements of the kind their place needs, and rows that are
// components moving with the focus and the state they have.
import { at, checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok }) => {
  const click = (sel) => page.click(at(sel));
  const handles = () => page.evaluate(async () => (await import('./vcsr_host.js')).stats().handles);

  await checkSteps(page, import.meta.url, ok);

  ok(await page.$$eval(at('.dots > g'), (gs) => gs.length === 2
    && gs.every((g) => g instanceof SVGGElement && g.firstChild instanceof SVGCircleElement)),
  'a component that is a part of a picture is made of SVG elements');
  ok(await page.$eval(at('table'), (t) => t.rows.length === 2 && t.rows[1].cells.length === 3),
    'one that is a row of a table is a row, with cells');
  ok(await page.$eval(at('.choice'), (s) => s.value === 'water' && s.selectedOptions[0].text === 'the water'),
    'ones that are the options of a bound <select> are chosen from');

  ok(await page.evaluate(() => {
    const is = (sel, ns) => [...document.querySelectorAll(sel)].every((n) => n.namespaceURI.endsWith(ns)) && document.querySelector(sel);
    return is('#app .pic, #app .pic > circle', '/svg') && is('#app .term, #app .term > mn', '/MathML');
  }), 'also with a root that HTML has no name for, and in a formula');
  ok(await page.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--wrap')) === '3px',
    'the styles of a component that is only another one are on the page');

  // a row that is a component keeps its elements, its state and the focus when it moves
  for (let i = 0; i < 2; i++) await click('.b-add');
  await click('.lines li:nth-child(1) .more');
  await page.evaluate(() => {
    window.line = document.querySelector('#app .lines li.open');
    window.line.querySelector('.pick').focus();
  });
  // without a click, which would take the focus
  await page.$eval(at('.b-turn'), (b) => b.click());
  ok(await page.evaluate(() => window.line === document.querySelector('#app .lines li:last-child')
    && window.line.matches('.open') && document.activeElement === window.line.querySelector('.pick')),
  'a row that moved is the same component: open, and with the focus');

  // components inside themselves, as deep as the data goes
  await click('.b-deep');
  ok(await page.$$eval(at('.branch'), (bs) => bs.length === 400 && bs.at(-1).textContent === 'end'),
    'a component 400 times inside itself');
  await click('.b-title');
  await click('.b-grow');
  ok(await page.$$eval(at('.branch'), (bs) => bs.length === 402), 'and the page goes on');

  // a dialog beside the page: closing it takes back the error that it still shows
  const dialog = () => page.$$eval('body > .ask', (all) => all.map((d) => d.textContent).join());
  await click('.b-ask');
  const open = await dialog();
  await click('.b-done');
  ok(open === 'no name' && await dialog() === '' && await page.$eval(at('.asks'), (p) => p.textContent) === '0askdone',
    'a view of its own writes what it shows as it leaves');

  // nothing is left behind
  const before = await handles();
  for (let i = 0; i < 5; i++) {
    await click('.b-alive');
    await click('.b-alive');
    await click('.b-turn');
  }
  ok(await handles() === before, `components that came and went 5 times left the same ${before} node handles`);
};
