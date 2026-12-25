// Browser check for testdata/control-edges, run by tools/browser-smoke/example.mjs
// (`make examples`). A user does the steps of steps.txt, and after each the page must be
// exactly what the native mock shows (renders.txt, asserted by src/controls_test.v).
import { checkSteps } from '../../tools/browser-smoke/steps.mjs';

export default async (page, { ok }) => {
  await checkSteps(page, import.meta.url, ok);
};
