# testdata/list-edges

One component holding the edge cases of `@for` (roadmap 5): every kind of source,
items of types only V knows (declared in another file or another module, enums, sum
types, arrays), names the generated code uses itself, three loops inside one
another, rows in a table, a `<select>` and SVG, repeated keys, and rows that move.

[`steps.txt`](steps.txt) is a list of commands to type in the page's first input, and
line *n* + 1 of [`renders.txt`](renders.txt) is the page after *n* of them. Both
backends must produce it:

- natively, `src/lists_test.v` runs the generated `lists.gen.v` on the mock DOM
  (`make test`). `RENDERS=1 make test` writes `renders.txt` anew: read its diff;
- in Chrome, [`check.mjs`](check.mjs) types the same commands into the wasm build, then
  checks what only a browser has: focus and selection while rows move, how many move,
  the value of a `<select>` whose options are rows (`make examples`).

It is a test fixture, not an example: `make screenshots` skips it.
