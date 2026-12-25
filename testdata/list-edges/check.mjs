// Browser check for testdata/list-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). The page is driven by the commands of steps.txt, and after each
// it must be exactly what the native mock renders (renders.txt, asserted by
// src/lists_test.v). Then what only a browser has: elements that move and keep their
// focus, a <select>'s value, SVG and table elements.
import { readFileSync } from 'node:fs';

const lines = (file) => readFileSync(new URL(file, import.meta.url), 'utf8').trimEnd().split('\n');

export default async (page, { ok }) => {
  const app = () => page.evaluate(() => document.querySelector('#app').innerHTML);
  const run = (cmd) => page.fill('#app .run', cmd);
  const text = (sel) => page.textContent(`#app ${sel}`);
  const handles = () => page.evaluate(async () => (await import('./vcsr_host.js')).stats().handles);

  const steps = lines('./steps.txt'), renders = lines('./renders.txt');
  let first = -1;
  for (let i = 0; i < renders.length && first < 0; i++) {
    if (i > 0) await run(steps[i - 1]);
    if (await app() !== renders[i]) first = i;
  }
  ok(first < 0 && renders.length === steps.length + 1, first < 0
    ? `the first render and the ${steps.length} after it are the native mock's`
    : `after ${first} steps (${steps[first - 1]}):\n       got:      ${await app()}\n       expected: ${renders[first]}`);

  // every loop's variables in a handler, after the outer row moved
  await run('posts');
  await page.click('#app .posts article:nth-child(2) p:nth-child(2) b:nth-child(2)');
  ok(await text('.log') === 'Hello/ann/1 10', 'a click in a nested row sees the variables of every loop');
  await run('posts');

  // rows are the elements their place needs
  await run('n 2');
  await run('order 1 2 3 4 5 6 7 8');
  await run('tags a u z');
  ok(await page.$$eval('#app .dots circle', (cs) => cs.length === 2 && cs.every((c) => c instanceof SVGCircleElement)),
    'rows in <svg> are SVG elements');
  ok(await page.$eval('#app .rows', (t) => t.rows.length === 8 && t.rows[0].cells.length === 2), 'rows of a table, and cells');
  const pick = () => page.$eval('#app .pick', (s) => s.value);
  ok(await pick() === 'u', 'a bound <select> gets its value back when the options that are rows change');
  await run('tags z u');
  ok(await pick() === 'u', 'also when they change places');
  await run('tags z');
  const none = await pick();
  await run('tags u z');
  ok(none === '' && await pick() === 'u', 'it shows no other while its option is gone');

  // rows move, and as few as possible: what is in them, the focus and the selection stay
  const li = (name) => `#app .moving [title="${name}"]`;
  await page.fill(`${li('task 7')} input`, 'typed in 7');
  await page.$eval(`${li('task 7')} input`, (e) => { e.focus(); e.setSelectionRange(2, 5); });
  await page.evaluate(() => {
    window.rows = [...document.querySelectorAll('#app .moving li')];
    window.moved = [];
    window.watch = new MutationObserver((ms) => ms.forEach((m) => window.moved.push(...[...m.addedNodes].map((n) => n.title))));
    window.watch.observe(document.querySelector('#app .moving'), { childList: true });
  });
  // the command arrives without a click, so the focus is not taken by the command line
  const send = async (cmd) => {
    await page.evaluate((c) => {
      window.moved = [];
      const line = document.querySelector('#app .run');
      line.value = c;
      line.dispatchEvent(new Event('input'));
    }, cmd);
    return page.evaluate(() => window.moved.join());
  };
  const order = () => page.$$eval('#app .moving li', (ls) => ls.map((l) => window.rows.indexOf(l) + 1).join(''));
  const moves = [
    ['order 8 1 2 3 4 5 6 7', 'task 8'],
    ['order 1 2 3 4 5 6 7 8', 'task 8'],
    ['order 1 7 3 4 5 6 2 8', 'task 7,task 2'],
    ['order 1 2 3 4 5 6 7 8', 'task 2,task 7'],
    ['order 2 3 4 5 1 6 7 8', 'task 1'],
  ];
  let wrong = '';
  for (const [cmd, want] of moves) {
    const got = await send(cmd);
    const ids = cmd.replace(/\D/g, '');
    if (got.split(',').sort().join() !== want.split(',').sort().join() || await order() !== ids) {
      wrong += ` [${cmd}: moved ${got}, order ${await order()}]`;
    }
  }
  ok(wrong === '', `the rows keep their elements, and only those out of order move${wrong}`);
  ok(await page.evaluate(() => {
    const e = document.activeElement;
    return e.value === 'typed in 7' && e.selectionStart === 2 && e.selectionEnd === 5 && e.closest('li').title === 'task 7';
  }), 'a row that moved keeps the focus, the text typed in it and the selection');
  await send('order 1 2 3 4 5 6 7 8');
  const reversed = await send('order 8 7 6 5 4 3 2 1');
  ok(await order() === '87654321' && reversed.split(',').length === 7, 'a reversed list moves all rows but one');
  ok(await page.evaluate(() => document.activeElement.value) === 'typed in 7', 'and still keeps the focus');

  // from any list to any other: the rows that stay put are a longest run of those in order
  let seed = 7, bad = '';
  const roll = (n) => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return (seed >>> 8) % n;
  };
  const longest = (a) => Math.max(0, ...a.reduce((runs, v) => [...runs, 1 + Math.max(0, ...runs.filter((_, i) => a[i] < v))], []));
  let was = [8, 7, 6, 5, 4, 3, 2, 1];
  for (let round = 0; round < 60 && bad === ''; round++) {
    const ids = [1, 2, 3, 4, 5, 6, 7, 8, 9].filter(() => roll(5) > 0)
      .map((id) => [roll(1000), id]).sort((a, b) => a[0] - b[0]).map((p) => p[1]);
    const put = (await send(`order ${ids.join(' ')}`)).split(',').filter((t) => t !== '').length;
    const want = ids.length - longest(ids.map((id) => was.indexOf(id)).filter((at) => at >= 0));
    const shown = await page.$$eval('#app .moving li', (ls) => ls.map((l) => l.title.replace('task ', '')).join(' '));
    if (put !== want || shown !== ids.join(' ')) bad = ` [${was} -> ${ids}: ${shown}, ${put} put in place instead of ${want}]`;
    was = ids;
  }
  ok(bad === '', `60 random lists: new rows are put in place, and as few of the others as can be${bad}`);

  // two-way binding to a signal of the item
  await page.fill('#app .notes input:nth-child(2)', 'hello');
  ok(await text('.notes') === 'n1hello', '@bind writes the signal of its item');
  const stars = '.posts article:nth-child(2) .stars';
  await page.fill(`#app ${stars}`, '4');
  ok(await page.$eval(`#app ${stars}`, (e) => e.nextSibling.data) === '5', 'also a number of an item whose type only V knows');

  // nothing is left behind
  const settle = async () => {
    for (const cmd of [...steps, 'order 1 2 3', 'tags t u', 'n 2']) await run(cmd);
    return handles();
  };
  const before = await settle();
  for (let i = 0; i < 5; i++) await settle();
  ok(await handles() === before, `6 rounds of all the steps leave the same ${before} node handles`);
};
