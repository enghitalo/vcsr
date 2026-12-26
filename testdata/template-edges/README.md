# testdata/template-edges

One component holding the template-language edge cases found by the review of PR
#15 (issues #16–#33) and by roadmap 4 (`@if` chains between text, in a table and
in SVG, and a condition guarding its row): `@if`/`@for` rows and their anchors, two
`@bind` inputs, `${}` in a handler, format specifiers, a keyword-named field, HTML5
character references, the `{{{{` escape, `<?` in text, and `<pre>`/`<textarea>`
newlines.

[`expected.html`](expected.html) is the render both backends must produce:

- natively, `src/edges_test.v` runs the generated `edges.gen.v` on the mock DOM
  (`make test`);
- in Chrome, [`check.mjs`](check.mjs) loads the wasm build and compares
  `#app`'s `innerHTML`, then drives the inputs and buttons (`make examples`).

[`nesting.txt`](nesting.txt) is what Chrome moves, for every element in 153 places of a
page: a list of places, then the elements that do not stay there. vcsr has to refuse these
and no others. `tests/phase_01_template_parser_test.v` asks vcsr, and `check.mjs` asks Chrome.

It is a test fixture, not an example: `make screenshots` skips it.
