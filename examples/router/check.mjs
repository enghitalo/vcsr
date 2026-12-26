// Browser check for the router example, run by tools/browser-smoke/example.mjs: links that show
// a page with no load, an address that says all there is to say, a page that stays while its
// parameter changes, and state that the pages share.
export default async (page, { ok, stats }) => {
  const at = () => page.evaluate(() => location.pathname + location.search);
  const text = (sel) => page.textContent(`#app ${sel}`);
  const names = () => page.$$eval('#app .dishes b', (bs) => bs.map((b) => b.textContent).join(', '));
  const here = () => page.$$eval('#app nav [aria-current=true]', (as) => as.map((a) => a.textContent).join(', '));
  const click = (sel) => page.click(`#app ${sel}`);
  const way = (to) => page.evaluate((step) => new Promise((done) => {
    addEventListener('popstate', () => setTimeout(done), { once: true });
    history[step]();
  }), to);
  const open = async (path) => {
    await page.goto(new URL(path, page.url()).href);
    await page.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted');
  };

  await page.evaluate(() => { window.same = true; });
  ok(await text('h1') === 'All recipes' && await here() === 'All', 'the page of / is there, and its link says so');
  await click('nav a[href="/for/dinner"]');
  ok(await at() === '/for/dinner' && await names() === 'Fried rice, Lemon pasta' && await here() === 'Dinner',
    'a link shows its page, which gets what the address says');

  await page.type('#app input', 'rice');
  ok(await at() === '/for/dinner?q=rice' && await names() === 'Fried rice', 'what is typed is in the address');
  await way('back');
  ok(await at() === '/' && await text('h1') === 'All recipes', 'and the way back does not go by every letter');
  await way('forward');
  ok(await page.inputValue('#app input') === 'rice' && await names() === 'Fried rice', 'the way forward has it again');

  await page.press('#app input', 'Enter');
  ok(await at() === '/recipes/fried-rice' && await text('h1') === 'Fried rice', 'Enter opens the first one');
  await click('.keep');
  ok(await text('.saved b') === '1' && await page.getAttribute('#app .keep', 'aria-pressed') === 'true', 'a star tells the header');
  await click('.more');
  await page.evaluate(() => { window.article = document.querySelector('#app article'); });
  await click('.after');
  ok(await text('h1') === 'Lemon pasta' && await text('.people b') === 'for 3' && (await text('article li')).startsWith('pasta')
    && await page.evaluate(() => document.querySelector('#app article') === window.article),
  'the next recipe is on the same page, which still knows for how many it is');
  ok(await page.getAttribute('#app .keep', 'aria-pressed') === 'false', 'and has a star of its own to get');
  await click('.keep');
  await click('.saved');
  ok(await names() === 'Fried rice, Lemon pasta' && await here() === 'Saved 2', 'Saved has the two');
  ok(await page.evaluate(() => window.same), 'and all of it with no page loaded');

  const before = (await stats()).handles;
  for (let i = 0; i < 10; i++) {
    await click('.dishes li:nth-child(1) a');
    await click('.after');
    await click('nav a[href="/for/lunch"]');
    await click('.saved');
  }
  ok((await stats()).handles === before, `10 rounds of the pages leak no handle (${before})`);

  await open('/recipes/tomato-soup');
  ok(await text('h1') === 'Tomato soup', 'an address opens its page');
  for (const path of ['/recipes/stone-soup', '/no/such/page']) {
    await open(path);
    ok(await text('h1') === 'Nothing on this plate' && await text('code') === path, `${path} says that there is none`);
  }

  // there is a page for whatever address the site has, and only for those
  const followed = (href) => page.evaluate((to) => {
    const a = Object.assign(document.createElement('a'), { href: to });
    document.body.append(a);
    let taken;
    addEventListener('click', (e) => { taken = e.defaultPrevented; e.preventDefault(); }, { once: true });
    a.click();
    a.remove();
    return taken;
  }, href);
  const { origin } = new URL(page.url());
  const theirs = ['mailto:cook@example.org', 'https://example.org/saved', `blob:${origin}/saved`, `view-source:${origin}/saved`];
  ok(await followed('/saved') && !(await Promise.all(theirs.map(followed))).includes(true),
    'a link to another site, or to another program, is for the browser');

  // the state the README shows
  await open('/recipes/pancakes');
  await click('.keep');
  await click('.after');
  await click('.keep');
  await click('.name');
  await page.mouse.move(0, 0);
  ok(await names() === 'Pancakes, Baked oats, Tomato soup, Lentil salad, Fried rice, Lemon pasta', 'the name of the site leads to the first page');
};
