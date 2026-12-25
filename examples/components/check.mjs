// Browser check for the components example, run by tools/browser-smoke/example.mjs: props
// that follow the page, events that reach it, a signal both write, state that stays with
// its row, and components that give back everything they took when they go.
export default async (page, { ok }) => {
  const has = (sel) => page.evaluate((s) => document.querySelectorAll(`#app ${s}`).length, sel);
  const titles = () => page.$$eval('#app .editable', (es) => es.map((e) => e.value).join(', '));
  const label = (sel) => page.getAttribute(`#app ${sel}`, 'aria-label');
  const click = (sel) => page.click(`#app ${sel}`);
  const handles = () => page.evaluate(async () => (await import('./vcsr_host.js')).stats().handles);

  ok(await has('.song') === 4 && await has('.song .star') === 20, 'a Song per track, each with its five Stars');
  ok(await label('header .stars') === 'Average: 4 of 5', 'the same component shows the average, with a label of its own');

  await click('.song:nth-child(2) .star:nth-child(1)');
  ok(await label('.song:nth-child(2) .stars') === 'Paper boats: 1 of 5' && await label('header .stars') === 'Average: 3 of 5',
    'a star that is clicked tells the page, and everything that shows the track follows');
  ok(await page.$eval('#app header .star', (b) => b.disabled) && await has('.song .star:disabled') === 0,
    'readonly is for the average alone');

  await page.fill('#app .search input', 'harbor');
  ok(await titles() === 'Slow harbor, Harbor lights', 'Search writes the signal of the page, which filters the songs');
  await click('.clear');
  ok(await has('.song') === 4 && await page.inputValue('#app .search input') === '', 'and clears it');

  // what is typed in a component is its own until the user is done
  const field = (n) => `#app .song:nth-child(${n}) .editable`;
  await page.click(field(4));
  await page.keyboard.press('End');
  await page.keyboard.type(' at last');
  await page.$eval('#app .sort', (b) => b.click()); // the focus stays in the field
  ok(await page.$eval(field(1), (i) => i.value === 'Harbor lights at last' && i === document.activeElement)
    && await label('.song:nth-child(1) .stars') === 'Harbor lights: 4 of 5', 'the row moves with what is typed in it, and the focus');
  await page.keyboard.press('Enter');
  ok(await label('.song:nth-child(1) .stars') === 'Harbor lights at last: 4 of 5', 'Enter tells the page the new title');
  await page.fill(field(1), 'x');
  await page.keyboard.press('Escape');
  await page.click('#app h2');
  ok(await titles() === 'Harbor lights at last, Slow harbor, Night bus, Paper boats', 'Esc takes back what was typed');

  // each component has styles of its own: both have an <input>
  const border = (sel) => page.$eval(`#app ${sel}`, (i) => getComputedStyle(i).borderTopColor);
  ok(await border('.search input') === 'rgb(200, 204, 212)' && await border('.editable') === 'rgba(0, 0, 0, 0)',
    'the styles of Search and Editable do not mix');

  const before = await handles();
  for (let i = 0; i < 10; i++) {
    await page.fill('#app .search input', 'night');
    await click('.song .star:nth-child(3)');
    await click('.clear');
    await click('.sort');
  }
  ok(await has('.song') === 4 && await handles() === before, `10 rounds of filtering, rating and sorting leak no handle (${before})`);
  await click('.song:nth-child(1) .remove');
  ok(await has('.song') === 3, 'Remove takes the song off the list');

  // the state the README shows
  await page.reload();
  await page.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted');
  await click('.sort');
  await page.click(field(2));
  ok(await titles() === 'Paper boats, Harbor lights, Slow harbor, Night bus', 'a fresh page starts over');
};
