// Browser check for the conditional example, run by tools/browser-smoke/example.mjs:
// of each @if / @else-if / @else chain only the branch that holds is in the DOM,
// a row's own bindings and handlers are live, and a row that goes away gives
// back everything it took.
export default async (page, { ok }) => {
  const has = (sel) => page.evaluate((s) => document.querySelectorAll(`#app ${s}`).length, sel);
  const text = (sel) => page.textContent(`#app ${sel}`);
  const handles = () => page.evaluate(async () => (await import('./vcsr_host.js')).stats().handles);

  ok(await has('.empty') === 1 && await has('.one') === 0 && await has('.many') === 0,
    'unread == 0: only the @if branch exists');
  ok(await has('.draft') === 0 && await has('.sent') === 0, 'a false @if with no @else renders nothing');

  await page.click('#app .receive');
  ok(await has('.one') === 1 && await has('.empty') === 0, '@else-if takes over at 1');
  await page.click('#app .receive');
  ok(await has('.many') === 1 && await has('.one') === 0 && await text('.many') === '2 new messages.',
    '@else takes over at 2, with its own text binding');
  await page.$eval('#app .many', (e) => { e.dataset.kept = 'yes'; });
  await page.click('#app .receive');
  ok(await text('.many') === '3 new messages.' && await page.$eval('#app .many', (e) => e.dataset.kept) === 'yes',
    'while its branch holds, the row is patched, not rebuilt');
  ok(await page.evaluate(() => {
    const [h2, status, actions] = document.querySelector('#app .inbox').children;
    return h2.localName === 'h2' && status.classList.contains('status') && actions.classList.contains('actions');
  }), 'the row sits where the chain is in the template');
  await page.click('#app .read');
  ok(await has('.empty') === 1 && await has('.many') === 0, 'back to the @if branch');

  const closed = await handles();
  await page.click('#app .toggle');
  ok(await has('.draft .subject') === 1 && await has('.hint') === 1 && await has('.preview') === 0,
    'the draft opens, with the @if branch of the chain inside it');
  ok(await text('.toggle') === 'Close', 'a binding outside the row follows the same signal');
  await page.fill('#app .subject', 'Lunch?');
  ok(await has('.hint') === 0 && await text('.preview b') === 'Lunch?', 'typing in the row switches its inner chain');
  await page.fill('#app .subject', '');
  ok(await has('.hint') === 1 && await has('.preview') === 0, 'and back');

  await page.fill('#app .subject', 'Report');
  await page.click('#app .toggle');
  ok(await has('.draft') === 0 && await handles() === closed, 'closing the draft gives back every node handle it took');
  await page.click('#app .toggle');
  ok(await page.$eval('#app .subject', (e) => e.value) === 'Report' && await text('.preview b') === 'Report',
    'a new row starts from the signals: what was typed is still there');

  // a handler in a row that removes the row it is in
  await page.evaluate(() => { window.oldSend = document.querySelector('#app .send'); });
  await page.click('#app .send');
  ok(await has('.draft') === 0 && await text('.sent') === 'Sent: 1' && await handles() === closed + 2,
    'Send (inside the draft) closes the draft and shows the @if below it');
  await page.evaluate(() => window.oldSend.click());
  ok(await text('.sent') === 'Sent: 1', 'the handler of a row that is gone does not run');

  // removing a focused node blurs it there and then; nothing may break
  await page.click('#app .toggle');
  await page.focus('#app .subject');
  await page.click('#app .toggle');
  ok(await has('.draft') === 0, 'a row that holds the focus can go away');

  const before = await handles();
  for (let i = 0; i < 25; i++) {
    await page.click('#app .toggle');
    await page.fill('#app .subject', 'x' + i);
    await page.click('#app .receive');
    await page.click('#app .toggle');
    if (i % 3 === 0) await page.click('#app .read');
  }
  await page.click('#app .read');
  ok(await handles() === before && await has('.empty') === 1,
    `25 rounds of opening, typing, receiving and closing leak no handle (${before})`);

  // the state the README shows: @else, an open draft with its own @else, a true @if
  await page.click('#app .receive');
  await page.click('#app .receive');
  await page.click('#app .toggle');
  await page.fill('#app .subject', 'Lunch?');
  ok(await page.evaluate(() => [...document.querySelectorAll('#app .many, #app .preview, #app .sent')].length) === 3,
    'three blocks on the page at once');
};
