// Browser check for the todo example, run by tools/browser-smoke/example.mjs: a row
// per item, rows that keep their elements while the list changes around them, and
// rows that give back everything they took when they go.
export default async (page, { ok }) => {
  const has = (sel) => page.evaluate((s) => document.querySelectorAll(`#app ${s}`).length, sel);
  const text = (sel) => page.textContent(`#app ${sel}`);
  const texts = () => page.$$eval('#app .todo summary', (ss) => ss.map((s) => s.textContent).join(', '));
  const handles = () => page.evaluate(async () => (await import('./vcsr_host.js')).stats().handles);

  ok(await texts() === '1. Water the plants, 2. Book the dentist, 3. Bake bread', 'a row per item, with its index');
  ok(await has('.todo:nth-child(3) .steps li') === 3 && await has('.todo:nth-child(2) .steps li') === 0,
    'a list inside a row has the rows of that item');
  ok(await has('.todo.done') === 1 && await has('.todo:nth-child(2) .check b') === 1,
    'class:done and an @if in a row follow the item');

  // the row moves with what the browser keeps in it: the open <details>
  await page.click('#app .todo:nth-child(3) summary');
  await page.$$eval('#app .todo', (rows) => rows.forEach((r, i) => { r.dataset.was = i + 1; }));
  await page.click('#app .sort');
  ok(await texts() === '1. Bake bread, 2. Book the dentist, 3. Water the plants', 'Sort puts the rows in the new order');
  ok(await page.$$eval('#app .todo', (rows) => rows.map((r) => r.dataset.was).join('')) === '321'
    && await page.$eval('#app .todo:nth-child(1) details', (d) => d.open), 'they are the same elements: what was open still is');

  await page.click('#app .todo:nth-child(1) .check');
  ok(await has('.todo:nth-child(1).done') === 1 && await text('.left') === '1 left', 'a click in a row acts on its item');

  await page.fill('#app .draft', 'Call Ana');
  await page.press('#app .draft', 'Enter');
  ok(await texts() === '1. Bake bread, 2. Book the dentist, 3. Water the plants, 4. Call Ana', 'Enter, or Add, puts a row at the end');
  ok(await page.$$eval('#app .todo', (rows) => rows.map((r) => r.dataset.was ?? 'new').join()) === '3,2,1,new',
    'and builds only that one');
  const four = await handles();

  await page.click('#app .tab:nth-child(2)');
  ok(await texts() === '1. Water the plants, 2. Call Ana' && await text('.tab.on') === 'open', 'a tab shows the rows it asks for');
  await page.click('#app .tab:nth-child(1)');
  ok(await has('.todo') === 4 && await handles() === four, 'and all of them again, with no handle left behind');

  for (let i = 0; i < 25; i++) {
    await page.fill('#app .draft', 'round ' + i);
    await page.click('#app .add');
    await page.click('#app .sort');
    for (const tab of [2, 3, 1]) await page.click(`#app .tab:nth-child(${tab})`);
    await page.click(`#app .todo:has-text("round ${i}") .remove`);
  }
  ok(await has('.todo') === 4 && await handles() === four, `25 rounds of adding, sorting, filtering and removing leak no handle (${four})`);

  for (let i = 0; i < 4; i++) await page.click('#app .todo:nth-child(1) .remove');
  ok(await has('.todo') === 0 && await text('.empty') === 'Nothing here.', 'with no item there is no row');

  // the state the README shows
  await page.reload();
  await page.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted');
  await page.fill('#app .draft', 'Call Ana');
  await page.click('#app .add');
  await page.click('#app .sort');
  await page.click('#app .todo:nth-child(1) summary');
  await page.click('#app .todo:nth-child(3) .check');
  ok(await has('.todo') === 4 && await has('.todo.done') === 2 && await text('.left') === '2 left', 'a fresh page starts over');
};
