// Browser check for testdata/typing-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). A user does the steps of steps.txt, and after each the page must be
// exactly what the native mock shows (renders.txt, asserted by src/typing_test.v). Then
// what only a browser has: fields with parts, the text cursor and two options that say the
// same.
import { at, checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok }) => {
  await checkSteps(page, import.meta.url, ok);

  // While a part of a date is missing the field holds nothing, and so does the signal: the
  // parts that are there must stay
  const parts = {
    date: ['2026-01-15', '03', '2026-03-15'],
    month: ['2026-01', 'M', '2026-03'],
    week: ['2026-W03', '07', '2026-W07'],
    time: ['10:15', '09', '09:15'],
    'datetime-local': ['2026-01-15T10:15', '03', '2026-03-15T10:15'],
  };
  for (const [kind, [before, keys, after]] of Object.entries(parts).flatMap(([k, p]) => ['', '-saved', '-around'].map((how) => [k + how, p]))) {
    const field = at(`.${kind}`);
    const now = async () => [await page.inputValue(field), await page.textContent(at(`label:has(.${kind})`))];
    await page.fill(field, before);
    await page.focus(field);
    await page.keyboard.press('Backspace');
    const missing = await now();
    await page.keyboard.type(keys);
    ok(missing.join() === ',' && (await now()).join() === `${after},${after}`,
      `a ${kind} is changed a part at a time: ${before}, nothing, ${after}`);
  }
  // one that is refused stays while it is typed, and goes when it is left
  await page.focus(at('.no-day'));
  await page.keyboard.press('Backspace');
  await page.keyboard.type('03');
  const typed = await page.inputValue(at('.no-day'));
  await page.focus(at('.word'));
  ok(typed === '2026-03-15' && await page.inputValue(at('.no-day')) === '', 'a date that is refused goes once it is left');

  // the text cursor stays where the user is typing, also when the text becomes another
  const typedAt = async (field, text, place, keys) => {
    await page.fill(at(field), text);
    await page.$eval(at(field), (e, i) => e.setSelectionRange(i, i), place);
    await page.keyboard.type(keys);
    return page.inputValue(at(field));
  };
  ok(await typedAt('.word', 'abcd', 1, 'XYZ') === 'aXYZbcd', '@bind leaves the cursor in the middle of a text');
  ok(await typedAt('.code', 'ab', 1, 'xy') === 'AXYB', 'and so does a handler that writes capitals');
  ok(await typedAt('.count', '14', 1, '23') === '1234', 'and a number');

  // the arrows of a number field
  await page.fill(at('.count-number'), '7');
  await page.keyboard.press('ArrowUp');
  await page.keyboard.press('ArrowUp');
  ok(await page.inputValue(at('.count')) === '9', 'an arrow changes a number, and its signal');

  // a click that is refused leaves both sides of a box as they were, once it is over
  await page.fill(at('.yes'), 'false');
  await page.click(at('.refused'));
  await page.evaluate(() => new Promise((done) => setTimeout(done)));
  ok(await page.$eval(at('.refused'), (e) => `${e.checked} ${e.indeterminate}`) === 'false true', 'a box that refuses a click is as it was, also if it is neither on nor off');

  // two options may have one value: the one that was chosen stays chosen
  await page.selectOption(at('.guests'), { label: 'two' });
  ok(await page.$eval(at('.guests'), (s) => s.selectedOptions[0].text) === 'two', 'the second of two options with the same value can be chosen');
  await page.fill(at('.word'), 'none');   // which is the text of an option
  ok(await page.$eval(at('.guests'), (s) => s.selectedOptions[0].text) === 'two', 'and stays chosen when the options change');

  // a box waits for the end of a click only when it is a box that was clicked
  const turned = await page.evaluate(([turn, yes, box]) => {
    const is = () => document.querySelector(box).checked, before = is();
    document.querySelector(turn).click();
    const after = is(), text = document.querySelector(yes);
    text.value = String(before);
    text.dispatchEvent(new Event('input', { bubbles: true }));
    return [after !== before, is() === before];
  }, [at('.turn'), at('.yes'), at('.undone')]);
  ok(turned.join() === 'true,true', 'a box turns at once by a button, and by a text');
};
