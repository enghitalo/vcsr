# Changelog

What changed for who uses vcsr. There is no release yet: this is `main`, the newest first. The
numbers are those of the [roadmap](docs/ROADMAP.md).

## December 2026

- **Markup that a browser would move is an error**, with its line: a `<div>` in a `<p>`, a
  `<tr>` right in a `<table>`. *Changed:* it used to compile, and then what follows it on the
  page was not where vcsr looks for it.
- **One set of documents** (12): a guide, what works, how it works, and this file.
- **`manifest.json` says what is true of each file** (10): type, `integrity`, whether it can be
  kept for good, and the routes. *Gone:* the fields for chunks, prefetch and optimization levels
  in `app.json` and in the manifest, which nothing did anything with. A word in `app.json` that
  says nothing is an error.
- **Pages for more than one address** (9): routes in `app.json`, `<Routes />`, and `vcsr.router`
  for the V of a component ([router](examples/router)).
- **`vcsr build` compiles the components** (8), writes what starts the page and the page itself,
  and `--release` makes it small. *Changed:* an app needs no `entry_d_wasm_browser.v`, no
  `app.js` and no wasm that was built before; the styles of the whole page are in
  `src/styles.css`.
- **Components in components** (7): `Prop`, signals, `Emitter`, `on_mount()` and `on_destroy()`
  ([components](examples/components)).
- **Events and forms** (6): modifiers, keys, `$event`, and `@bind` on every kind of field
  ([forms](examples/forms)).
- **`@for`** (5): a row for each item, matched by `:key` ([todo](examples/todo)).
- **`@[vcsr.Component]`** in place of `@[component]`, which V's master refuses. vcsr still
  reads the old one.
- **`@if`, `@else-if`, `@else`** (4) ([conditional](examples/conditional)).

## November 2026

- **Styles for one component** (3), by an attribute, with `class:name` ([styling](examples/styling)).
- **The template language** (2): whitespace, void elements, character references, text with
  `{{ }}` in it, errors with their line ([template-basics](examples/template-basics)).

## October 2026

- **One browser side for every module** (1), which vcsr brings along. *Changed:* a link or a
  form with a handler does what it always does, where before every event was prevented.
- V v3, wasi-sdk 34, and the new API of vanilla.

## June 2026

- The first version: the parser, the generator, `vcsr gen`, `build`, `serve`, `wasm` and
  `update`, and a counter that V and clang compile for the browser.
