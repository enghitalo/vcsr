// Browser check for testdata/form-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). A user does the steps of steps.txt, and after each the page must be
// exactly what the native mock shows (renders.txt, asserted by src/forms_test.v). Then
// what only a browser has: navigation, the text cursor and input methods.
import { at, checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok }) => {
  const log = () => page.textContent(at('.log'));

  await page.evaluate(() => { window.sameDocument = true; });
  await checkSteps(page, import.meta.url, ok);
  ok(await page.evaluate(() => window.sameDocument === true && location.hash === ''),
    'the forms that were sent and the link did not leave the page');

  // the text cursor stays where the user is typing
  await page.fill(at('.name'), 'abcd');
  await page.$eval(at('.name'), (e) => e.setSelectionRange(1, 1));
  await page.keyboard.type('XYZ');
  ok(await page.inputValue(at('.name')) === 'aXYZbcd', '@bind leaves the cursor in the middle of a text');

  // what a key means to an input method is not for the page
  await page.click(at('.clear'));
  const key = (init) => page.$eval(at('.keys'), (e, i) => {
    e.dispatchEvent(i ? new KeyboardEvent('keydown', { bubbles: true, ...i }) : new Event('keydown'));
  }, init);
  await key({ key: 'x', isComposing: true });
  const composing = await log();
  await key(null); // a browser that fills a form in sends these
  await key({ key: 'x' });
  ok(composing === '' && await log() === 'key', 'a key that picks a word is not a key of the page');

  // nothing is left behind, and what was given back is used again
  const held = () => page.evaluate(async () => {
    const { handles, table } = (await import('./vcsr_host.js')).stats();
    return `${handles} node handles, in a table of ${table}`;
  });
  const open = async (word) => {
    await page.click(at('.open-brief'));
    await page.fill(at('.word'), word);
    await page.click(at('.end'));
  };
  await open('first');
  const before = await held();
  for (let i = 0; i < 5; i++) await open(`word ${i}`);
  ok(await held() === before, `a form that came and went 5 times left the same ${before}`);
};
