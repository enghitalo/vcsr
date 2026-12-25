# Working on vcsr

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) says what each folder does, and
[docs/ROADMAP.md](docs/ROADMAP.md) what is next. The rules of vcsr are those of
[vanilla](https://github.com/enghitalo/vanilla/blob/main/CONTRIBUTING.md), and one before them:

0. **vcsr does not change V.** It writes plain V, which the `v` of anybody compiles.
1. Don't slow it down.
2. Keep abstraction to a minimum.
3. Don't complicate it.

## To begin

What [the README](README.md#install) asks for, and Chrome. The folder has to be called
`vcsr`: V finds `import vcsr.parser` by it. (To test an app of yours natively from somewhere
else, link it: `ln -s "$PWD" ~/.vmodules/vcsr`.)

```sh
make test             # the native tests, and those of every example
make examples         # each example, and each page of testdata/, built and used in Chrome
make examples RELEASE=   # the same with the quick builds
make screenshots      # the examples, with a new screenshot.png of each
make fmt              # v fmt
```

One test: `v -enable-globals test tests/phase_01_template_parser_test.v`. One page:
[tools/browser-smoke](tools/browser-smoke). The effects that are running are in a global, which
is what `-enable-globals` is for. Without a wasi-sdk or `node`, the parts of phase 07, 08 and 20
that need them are left out, and say so.

CI runs all of this for a pull request, with the V in `.v-version`, and each day with the
newest V and vanilla.

`tests/`, `cmd/vcsr/` and `examples/serve-with-vanilla/` have a `v.mod` of their own for a
reason: V looks for a module in the project of the program first, so without it the
`import runtime` of vanilla would find the `runtime/` of vcsr.

## Where a test goes

- **What a function gives back**: in the `tests/phase_*` of its part. The numbers are the order
  that they were made in.
- **What shows on the page**: a line in the `steps.txt` of a page of `testdata/`, and what the
  page is after it in `renders.txt`. The native test and Chrome do the same steps, and have to
  give the same HTML: the mock page is only worth something while it does as Chrome does.
- **What only a browser has** (the focus, the layout, what is typed): the `check.mjs` beside it.
- **A mistake in a template**: the whole message, with its line.
- **Something new to show**: an example, with a screenshot in its README.

A test that has never failed says little. Break the code that it is about, and see it fail.

## The code of a pass

The parser, the slots, the styles and the generator each take values and give values back:

- no file is read or written in there (`toolchain`, `bundle` and `cmd` do that), and nothing is
  kept between two calls;
- a mistake of who uses vcsr is an error with its line, and never a panic;
- the same input gives the same bytes: no time, no random number, nothing in the order of a
  map. A file that is served has a hash of what is in it for a name.

## What it generates

- Plain V, with imports of `vcsr` and of the modules of the app.
- Functions at the top level with a pointer to what they work on, and no closures
  ([why](docs/WASM.md#closures)).
- A value of the app is only ever a text or an attribute of the page, by `textContent` or
  `setAttribute`. It is never put together with HTML.
- `*.gen.v` is not in git, and nobody edits it.

## How fast

Measure before and after: [bench](bench) has the front end, with `-prod`. A component takes it
some 50 µs, and V and clang take seconds, so there it is seldom worth a line that is harder to
read. In the page it is: what counts there is how often the module calls the page, and what a
write runs that it does not have to.

To know what V makes of something, read the C (`v -o out.c .`) rather than guess:

- `src[a..b]` of a string copies it. `src[i]` does not.
- `'${x}'` allocates. For a text put together in many steps, `strings.new_builder(size)` and
  `write_string`.
- `[]T{cap: n}` allocates once for `n` pushes, and `[N]T{}` sets N values each time.
- `@[inline]` for what is small and called a lot. `@[direct_array_access]` leaves out the checks
  of an index, so only where the loop makes them.
- Nothing is given back in a page (`-gc none`): what runs for each event should allocate little.

## A pull request

One thing at a time, with its tests, and the documents that it changes:
[docs/STATUS.md](docs/STATUS.md) if something works that did not, and [CHANGELOG.md](CHANGELOG.md)
if who uses vcsr would want to know. If the page looks different, a picture of before and after.
