// What a user does on the page of a fixture, done in Chrome with mouse and keyboard: each
// line of its steps.txt is `<action> <selector> [<argument>]`, or `history back` (or
// `forward`). After each, the page must show what the native mock DOM does (renders.txt, see
// testdata/steps/steps.v).
import { readFileSync } from 'node:fs';

const held = { ctrl: 'Control', shift: 'Shift', alt: 'Alt', meta: 'Meta' };

// at is a selector inside the mounted app.
export const at = (sel) => `#app ${sel}`;

const act = {
  // forced: a button that is disabled is clicked too, for nothing
  click: (page, sel, keys) => page.click(at(sel), { force: true, modifiers: keys.split('+').filter(Boolean).map((k) => held[k]) }),
  input: async (page, sel, value) => (await page.$eval(at(sel), (e) => e.localName) === 'select'
    ? page.selectOption(at(sel), value) : page.fill(at(sel), value)),
  check: (page, sel) => page.check(at(sel)),
  uncheck: (page, sel) => page.uncheck(at(sel)),
  press: async (page, sel, keys) => {
    await page.focus(at(sel));
    await page.keyboard.press(keys.split('+').map((k) => held[k] ?? k).join('+'));
  },
  // a key at a time, in place of what the field holds
  type: async (page, sel, text) => {
    await act.press(page, sel, 'ctrl+a');
    for (const key of text) await page.keyboard.press(key);
  },
  // in the page, whose listener came first: it has followed when this one hears of it
  history: (page, way) => page.evaluate((to) => new Promise((done) => {
    addEventListener('popstate', done, { once: true });
    history[to]();
  }), way),
};

export async function doStep(page, step) {
  const [, action, sel, arg = ''] = step.match(/^(\S+) (\S+) ?(.*)$/);
  await act[action](page, sel, arg);
}

// linesOf is the lines of a file of the fixture whose check.mjs is `check` (its
// import.meta.url).
export const linesOf = (check, file) => (
  readFileSync(new URL(file, check), 'utf8').replace(/\n$/, '').split('\n'));

// shown is the markup of the page, then what each form field holds, in one line, once what
// the last step left for later is done and a frame was drawn.
const shown = (page) => page.evaluate(async () => {
  await new Promise((done) => { requestAnimationFrame(() => setTimeout(done)); });
  const app = document.querySelector('#app');
  const fields = [...app.querySelectorAll('input, select, textarea')].map((f) => (
    ['checkbox', 'radio'].includes(f.type) ? (f.checked ? 'on' : 'off') : f.value));
  return `${app.innerHTML} ${fields.join('|')}`.replaceAll('\n', '\\n');
});

// checkSteps does the steps of a fixture and compares the page after each.
export async function checkSteps(page, check, ok) {
  // a step may change the size of the page between the press of a button and its release
  // (leaving a field can): the button must not move away meanwhile, as it does in a page
  // that is centered
  await page.addStyleTag({ content: 'body { place-items: start }' });
  const steps = linesOf(check, 'steps.txt'), renders = linesOf(check, 'renders.txt');
  let first = -1, got = '';
  for (let i = 0; i < renders.length && first < 0; i++) {
    if (i > 0) await doStep(page, steps[i - 1]);
    got = await shown(page);
    if (got !== renders[i]) first = i;
  }
  ok(first < 0 && renders.length === steps.length + 1, first < 0
    ? `the first render and the ${steps.length} after it are the native mock's`
    : `after ${first} steps (${steps[first - 1]}):\n       got:      ${got}\n       expected: ${renders[first]}`);
}
