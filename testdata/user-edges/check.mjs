// Browser check for testdata/user-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). A user does the steps of steps.txt, and after each the page must be
// exactly what the native mock shows (renders.txt, asserted by src/user_test.v).
import { checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok }) => {
  await checkSteps(page, import.meta.url, ok);
  // what the markup does not show: a property is set where the attribute only says how an
  // element starts
  const props = () => page.evaluate(() => [document.querySelector('#app audio').muted, document.querySelector('#app .some').indeterminate].join());
  const off = await props();
  await page.click('#app .on');
  const on = await props();
  await page.click('#app .on');
  ok(off === 'false,false' && on === 'true,true' && await props() === off, ':muted and :indeterminate follow their signal');
};
