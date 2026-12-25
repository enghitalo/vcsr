# browser-smoke — an app in a real browser

`example.mjs` opens an app that `vcsr build` made in Chrome, and does with it what a user
does: it serves the `dist/`, waits until the app is on the page, and runs the `check.mjs` of
the app, which clicks, types and compares. Any error of the page or of its console fails it.

```sh
make examples            # build every example and the edge cases of testdata/, and check each
make examples RELEASE=   # the same with the quick builds
make screenshots         # the examples alone, with a new screenshot.png of each
```

For one of them:

```sh
make browser-deps                          # once: npm ci, for Playwright. Chrome is yours
vcsr build examples/counter
node tools/browser-smoke/example.mjs examples/counter --no-shot
```

It exits with 0 if all is well. `CHROME_BIN=/usr/bin/chromium` says which browser to run
([launch.mjs](launch.mjs)); with none on the system it is the one of Playwright
(`npx playwright install chromium`).

## Files

- [example.mjs](example.mjs): the server, the page and the screenshot (framed around `#app`,
  and written to `examples/<name>/screenshot.png`)
- [steps.mjs](steps.mjs): does the `steps.txt` of a fixture of `testdata/` with the mouse and
  the keyboard, and compares the page with its `renders.txt` after each. The native test does
  the same on the mock DOM, so the two can't drift apart
- [launch.mjs](launch.mjs): finds the browser

The server is in the same process as the browser, and both go when it ends, after a minute at
the most. It has the content types and the headers that matter to the app, and no more: what
vanilla answers for a `dist/` is in
[phase 09](../../tests/phase_09_vanilla_manifest_test.v).
