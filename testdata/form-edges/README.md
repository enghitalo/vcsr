# testdata/form-edges

One component holding the edge cases of events and form fields (roadmap 6): a field of
each kind bound to a signal of each type, options whose value changes, fields that refuse
what the user did, boolean attributes, every modifier, forms that close themselves, and
fields in rows.

[`steps.txt`](steps.txt) is what a user does, one action per line, and line *n* + 1 of
[`renders.txt`](renders.txt) is what the page shows after *n* of them: its markup, then
what each form field holds. Both backends must produce it:

- natively, `src/forms_test.v` does the steps on the mock DOM (`make test`).
  `RENDERS=1 make test` writes `renders.txt` anew: read its diff;
- in Chrome, [`check.mjs`](check.mjs) does the same steps with mouse and keyboard on the
  wasm build, then checks what only a browser has: that no form or link leaves the page,
  the text cursor, and input methods (`make examples`).

It is a test fixture, not an example: `make screenshots` skips it.
