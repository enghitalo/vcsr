// Browser check for testdata/route-edges, run by tools/browser-smoke/example.mjs (`make
// examples`). A user does the steps of steps.txt, and after each the page must be exactly what
// the native mock shows (renders.txt, asserted by src/shell_test.v). Then what only a browser
// has: a page that is never loaded again, scrolling, places in a page, other tabs, and the
// addresses that the app has no page for.
import { at, checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok, stats, errors }) => {
  const where = () => page.evaluate(() => location.pathname + location.search + location.hash);
  const title = () => page.textContent(at('main h1'));
  const loaded = () => page.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted');
  const history = (way) => page.evaluate((to) => new Promise((done) => {
    addEventListener('popstate', () => requestAnimationFrame(() => requestAnimationFrame(done)), { once: true });
    window.history[to]();
  }), way);
  const y = () => page.evaluate(() => Math.round(scrollY));
  const scroll = (to) => page.evaluate((top) => scrollTo({ top, behavior: 'instant' }), to);
  const atPlace = async () => await where() === '/docs/long#place' && await page.$eval('#place',
    (e) => e.matches(':target') && Math.round(e.getBoundingClientRect().top) === 0);

  await page.evaluate(() => { window.same = document.title; });
  await checkSteps(page, import.meta.url, ok);
  ok(await page.evaluate(() => window.same === document.title), 'and the browser never loaded the page again, nor ran a script that it was led to');
  const nowhere = errors.splice(0);
  ok(nowhere.length === 6 && nowhere.every((e) => e.endsWith('is no address to visit')), `the console says which addresses were none (${nowhere.length})`);

  // a page starts at its top, and the way back at the place where it was left
  await page.click(at('.docs'));
  await scroll(2000);
  await page.$eval(at('.i7'), (a) => a.click());
  ok(await title() === 'item 7' && await y() === 0, 'a page starts at its top');
  await history('back');
  ok(await title() === 'docs' && await y() === 2000, `and the way back leads to where it was left (${await y()})`);
  const smooth = await page.addStyleTag({ content: 'html { scroll-behavior: smooth }' });
  const now = await page.$eval(at('.up'), (a) => { a.click(); return scrollY; });
  ok(now === 0 && await where() === '/docs/a/', 'so does one that is as long as the one before, at once');
  await smooth.evaluate((style) => style.remove());
  await page.$eval(at('.i7'), (a) => a.click());
  await page.$eval(at('.place'), (a) => a.click());
  await page.waitForTimeout(50);
  ok(await atPlace(), 'an address that names a place in the page leads there');
  await page.click(at('.home'));
  await page.click(at('.old'));
  await page.waitForTimeout(50);
  ok(await atPlace(), 'so does one that a page sends the user on to, in place of its own');
  await history('back');
  ok(await title() === 'home', 'which the way back does not go by');
  await page.click(at('.docs'));
  await scroll(2000);
  await page.$eval(at('.b-replace'), (b) => b.click());
  ok(await y() === 2000 && await where() === '/docs?q=replaced', 'one that replaces another stays where it is');

  // an address that is opened, and not reached by a link
  const base = new URL(page.url()).origin;
  await page.goto(`${base}/docs/long#place`);
  await loaded();
  await page.waitForTimeout(50);
  ok(await atPlace(), 'an address that is opened leads to the place that it names');
  await scroll(700);
  await page.addInitScript(() => addEventListener('DOMContentLoaded', () => { document.documentElement.style.scrollBehavior = 'smooth'; }));
  await page.reload();
  await loaded();
  ok(await y() === 700, 'a page that is loaded again is where the user left it');
  await page.goto(`${base}/docs/long`);
  await loaded();
  await scroll(700);
  await page.goto(`${base}/docs/long`);
  await loaded();
  ok(await y() === 0, 'but not one that is opened again');
  await page.goto(`${base}/docs`);
  await loaded();
  await scroll(300);
  await page.goBack();
  await loaded();
  ok(await where() === '/docs/long' && await y() !== 300, 'nor where they left another one');
  await scroll(500);
  await Promise.all([page.waitForEvent('load'), page.$eval(at('.b-leave'), (b) => b.click())]);
  await loaded();
  await page.goBack();
  await loaded();
  ok(await where() === '/docs/long' && await y() === 500, 'the way back to it, from what the app has no page for, leads to where they left it');
  await page.goto(`${base}/items/41?q=x`);
  await loaded();
  ok(await title() === 'item 41' && (await page.textContent(at('.at'))).startsWith('/items/41 q=x'), 'an address opens its page');
  let loads = 0;
  page.on('load', () => { loads++; });
  await page.goto(`${base}/moved#there`);
  await loaded();
  await page.waitForTimeout(100);
  ok(await where() === '/items/1' && loads === 1, 'one that sends the user on is loaded once');
  await page.goto(`${base}/shut`);
  await loaded();
  await page.evaluate(() => { window.same = true; });
  await page.click(at('.i7'));
  ok(await where() === '/items/7' && await page.$(at('main')) === null, 'the app knows its pages before there is a place for them');
  await page.click(at('.b-enter'));
  ok(await title() === 'item 3' && await page.evaluate(() => window.same), 'and has it when one is visited, which no load takes away');
  const long = 'x'.repeat(700);
  await page.goto(`${base}/items/${long}`);
  await loaded();
  ok(await title() === `item ${long}`, 'however long it is');
  await page.goto(`${base}/caf%C3%A9/a%2Fb`);
  await loaded();
  ok(await title() === 'a/b', 'with what its parts say, whatever is in them');

  // a page can have more on it than the app, and be there before it
  const early = await page.context().browser().newPage();
  await early.addInitScript(() => {
    if (location.search) Object.defineProperty(window, 'sessionStorage', { get() { throw new Error('none'); } });
    addEventListener('DOMContentLoaded', () => document.body.insertAdjacentHTML('afterbegin', '<p id="own" style="height: 5000px">own</p>'));
  });
  await early.route('**/*.wasm', (r) => setTimeout(() => r.continue(), 300));
  const readTo = (y, open) => open().then(() => early.evaluate((to) => scrollTo(0, to), y))
    .then(() => early.waitForFunction(() => document.documentElement.dataset.vcsr === 'mounted'))
    .then(() => early.evaluate(() => scrollY));
  ok(await readTo(900, () => early.goto(`${base}/docs#own`)) === 900 && await readTo(1200, () => early.reload()) === 1200,
    'an app that comes late leaves the user where they are');
  ok(await readTo(0, () => early.goto(`${base}/docs?r`)) === 0, 'and it comes to a browser that keeps nothing for a page');
  await early.close();

  // the links that are not for the app to follow
  await page.evaluate(() => { window.same = true; });
  const [tab] = await Promise.all([page.context().waitForEvent('page'), page.click(at('.i7'), { modifiers: ['Control'] })]);
  await tab.waitForURL('**/items/7');
  await tab.close();
  ok(await title() === 'a/b' && await page.evaluate(() => window.same), 'Ctrl and a click open the page in another tab, and this one stays');
  const click = (attrs, how = {}) => page.evaluate(([more, init]) => {
    const a = Object.assign(document.createElement('a'), { textContent: 'x', href: '/items/5', ...more });
    document.querySelector('#app').append(a);
    let followed;
    addEventListener('click', (e) => { followed = e.defaultPrevented; e.preventDefault(); }, { once: true });
    a.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, ...init }));
    a.remove();
    return followed;
  }, [attrs, how]);
  let others = 0;
  for (const how of [{ shiftKey: true }, { altKey: true }, { metaKey: true }, { ctrlKey: true }, { button: 1 }]) {
    if (!(await click({}, how))) others++;
  }
  ok(others === 5 && await title() === 'a/b', 'so do Shift, Alt, Meta and the other buttons');
  await page.dispatchEvent(at('.held'), 'mousedown');
  ok((await page.textContent(at('.log'))).startsWith('1') && await title() === 'a/b', 'a handler of another event does not follow the link it is on');
  ok(await click({}) && await title() === 'item 5', 'a link that is added to the page is followed as well');
  ok(await click({ href: '?q=1#there' }) && await where() === '/items/5?q=1#there', 'and one to a place in this page as another address has it');
  const huge = 'x'.repeat(200000);
  ok(await click({ href: `/items/${huge}` }) && await title() === `item ${huge}` && await click({}) && await title() === 'item 5',
    'and one to an address of 200,000 letters');
  ok(!(await click({ target: '_self' })) && !(await click({ target: '_blank' })) && !(await click({ download: 'x' }))
    && !(await click({ href: 'https://example.org/items/5' })) && !(await click({ href: '/items' }))
    && !(await click({ href: '#there' })) && !(await click({ href: 'https://[' })),
  'one with a target or a download, to another site, to no page of the app, to a place in this one or to nowhere, is for the browser');

  // what the app has no page for is loaded: here, the app again, with no page to show
  for (const [sel, more] of [['.b-leave', 1], ['.b-swap', 0]]) {
    await page.click(at('.i7'));
    await page.evaluate(() => { window.same = true; });
    const before = await page.evaluate(() => window.history.length);
    await Promise.all([page.waitForEvent('load'), page.click(at(sel))]);
    await loaded();
    const added = await page.evaluate(() => window.history.length) - before;
    ok(await where() === '/nothing/here' && !(await page.evaluate(() => window.same)) && added === more
      && (await page.innerHTML(at('main > div'))) === '<!---->', `an address with no page is loaded, and shows none (${added} more in the history)`);
  }

  // two pages that send the user to each other: the browser takes some 200 addresses in ten
  // seconds, and this is more
  await page.goto(`${base}/ping`);
  await loaded();
  const [loop] = errors.splice(0);
  ok(await title() === 'bounce' && /brought another one 1000 times, and stops here/.test(loop), 'two pages that send the user to each other do so a thousand times, and the console says it');
  await page.click(at('.i7'));
  await page.click(at('.i8'));
  ok(await title() === 'item 8', 'the app goes on');
  await page.waitForFunction(() => location.pathname === '/items/8/', null, { timeout: 15000 });
  await history('back');
  // (it may have heard of the first link too)
  ok(['bounce', 'item 7'].includes(await title()), 'and so does the browser, as soon as it takes an address again');
  errors.splice(0);

  // nothing is left behind
  await page.click(at('.home'));
  const { handles } = await stats();
  for (let i = 0; i < 5; i++) {
    for (const sel of ['.i7', '.pair', '.docs', '.food', '.home']) await page.$eval(at(sel), (a) => a.click());
  }
  ok((await stats()).handles === handles, `pages that came and went 5 times left the same ${handles} node handles`);
};
