# testdata/component-edges

A page and the components in it, for the edge cases of child components (roadmap 7): props
of every kind of type, also of another module; events with and without a value; a signal
that both write; components as rows of a list, of a table and of a picture, as options, as
branches, inside others of their kind, and as all there is to another; state and hooks.

[`steps.txt`](steps.txt) is what a user does, one action per line, and line *n* + 1 of
[`renders.txt`](renders.txt) is what the page shows after *n* of them: its markup, then
what each form field holds. Both backends must produce it:

- natively, `src/page_test.v` does the steps on the mock DOM (`make test`).
  `RENDERS=1 make test` writes `renders.txt` anew: read its diff;
- in Chrome, [`check.mjs`](check.mjs) does the same steps with mouse and keyboard on the
  wasm build, then checks what only a browser has: SVG and table elements, the options of
  a `<select>`, and the focus in a component that moves (`make examples`).

`app.json` says that the page starts with `Page`: `Ask`, which only the native test uses, is
in no other component either.

It is a test fixture, not an example: `make screenshots` skips it.
