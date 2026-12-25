// Browser check for the forms example, run by tools/browser-smoke/example.mjs: a field of
// each kind that shows its signal and writes it, events that say what happened, and what
// the browser does with a form by itself.
export default async (page, { ok }) => {
  const text = (sel) => page.textContent(`#app ${sel}`);
  const value = (sel) => page.inputValue(`#app ${sel}`);
  const count = (sel) => page.locator(`#app ${sel}`).count();
  const place = () => page.$eval('#app .place input:checked', (n) => n.value);
  const lines = () => page.$$eval('#app .booked li', (ls) => ls.map((l) => l.firstChild.data).join(' | '));
  const at = page.url();

  ok(await value('.guests') === '2' && await value('.time') === '19:30' && await value('.deposit') === '7.5'
    && await place() === 'inside' && !await page.isChecked('#app .asks input'), 'every field shows what its signal holds');
  ok(await page.isDisabled('#app .book') && await count('.time option:disabled') === 1,
    'Book and the time that is full are disabled');

  // @bind: the field writes a string, an int, a float, an enum, a bool
  await page.click('#app .name');
  await page.keyboard.type('Ana');
  ok(await page.isEnabled('#app .book'), 'typing a name enables Book: the attribute goes away');
  await page.fill('#app .guests', '4');
  await page.fill('#app .deposit', '2.5');
  ok(await text('.total') === 'Deposit: 10.00', 'number fields write numbers: 4 × 2.5');
  await page.click('#app .guests');
  await page.keyboard.press('End');
  await page.keyboard.press('Backspace');
  ok(await value('.guests') === '' && await page.isDisabled('#app .book'), 'an empty number is 0, and the field stays empty');
  await page.keyboard.type('13');
  ok(await value('.guests') === '13' && await page.isDisabled('#app .book'), '13 guests are too many');
  await page.keyboard.press('Backspace');
  await page.keyboard.press('Backspace');
  await page.keyboard.type('4');
  await page.selectOption('#app .time', '21:00');
  await page.click('#app .place:nth-child(3)');
  ok(await place() === 'terrace', 'a click on the label chooses its radio button');
  await page.click('#app .asks');
  await page.fill('#app .request', 'A high chair');

  // $event: what was typed, in the handler
  await page.click('#app .voucher');
  await page.keyboard.type('vcsr');
  ok(await value('.voucher') === 'VCSR' && await text('.total') === 'Deposit: 9.00', '$event.value is what was typed; the voucher takes 10% off');

  // Enter sends the form; .prevent keeps the browser on the page
  await page.keyboard.press('Enter');
  ok(await lines() === 'Ana: 4 at 21:00, terrace (A high chair)', 'Enter books, with the value and the type of each field');
  ok(page.url() === at, 'and the page is still there: @submit.prevent');
  ok(await value('.name') === '' && await place() === 'inside' && await value('.time') === '19:30' && await count('.request') === 0,
    'the fields show the signals that were written back');

  // a key by its name
  await page.fill('#app .name', 'Bia');
  await page.fill('#app .guests', '3');
  await page.keyboard.press('Escape');
  ok(await value('.name') === '' && await value('.guests') === '2', 'Esc clears the form: @keydown.esc');

  await page.fill('#app .name', 'Bia');
  await page.click('#app .book');
  await page.click('#app .booked li:nth-child(1) .cancel');
  ok(await lines() === 'Bia: 2 at 19:30, inside', 'a click books too, and Cancel takes one away');

  // the state the README shows
  await page.fill('#app .name', 'Caio');
  await page.fill('#app .guests', '5');
  await page.selectOption('#app .time', '21:00');
  await page.click('#app .place:nth-child(3)');
  await page.click('#app .asks');
  await page.fill('#app .request', 'Away from the door, please');
  await page.fill('#app .voucher', 'vcsr');
  await page.evaluate(() => document.activeElement.blur());
  ok(await text('.total') === 'Deposit: 33.75', 'a form filled in shows its total');
};
