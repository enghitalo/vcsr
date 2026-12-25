# vcsr examples

Each one but the last two is a folder that `vcsr build` compiles to a page:

```sh
vcsr build examples/<name>      # examples/<name>/src → examples/<name>/dist
vcsr serve examples/<name>      # open http://localhost:3000
make examples                   # build all of them and check each in Chrome
```

| Example | Demonstrates | Renders |
|---|---|---|
| [counter](counter) | one component: a signal, a computed value, a click handler | ✅ in Chrome ([screenshot](counter/screenshot.png)) |
| [template-basics](template-basics) | the template language: mixed text, expressions in `{{ }}`, `@bind` on a void `<input>`, entities, whitespace | ✅ in Chrome ([screenshot](template-basics/screenshot.png)) |
| [styling](styling) | component styles: scoped `.css` per component, `@media`, `@keyframes`, `class:` and `:class` bindings | ✅ in Chrome ([screenshot](styling/screenshot.png)) |
| [conditional](conditional) | `@if` / `@else-if` / `@else`: blocks that come and go, a chain nested in a block, live bindings inside | ✅ in Chrome ([screenshot](conditional/screenshot.png)) |
| [todo](todo) | `@for` with `:key`: rows that come, go and move with their elements, a list inside a row | ✅ in Chrome ([screenshot](todo/screenshot.png)) |
| [forms](forms) | `@bind` on every kind of field, in the signal's type; `$event`, `.prevent` and keys; `:disabled` | ✅ in Chrome ([screenshot](forms/screenshot.png)) |
| [components](components) | a page made of components: props that follow it, events that reach it, a signal both write, state of their own, `on_mount()` | ✅ in Chrome ([screenshot](components/screenshot.png)) |
| [router](router) | several pages: routes in `app.json`, parameters as props, plain links, the query as state, what the pages share | ✅ in Chrome ([screenshot](router/screenshot.png)) |
| [serve-with-vanilla](serve-with-vanilla) | serving a built `dist/` with the [vanilla](https://github.com/enghitalo/vanilla) HTTP server via its `static_assets` module | ✅ (serves `testdata/fixture-app`) |
| [spa](spa) | the *target* authoring experience: code splitting, a store, async fetch | ❌ illustrative — uses features still on the [roadmap](../docs/ROADMAP.md) |

Edge cases that aren't worth an example live in `testdata`, and `make test` and
`make examples` check them too, natively and in Chrome:
[`template-edges`](../testdata/template-edges) and [`list-edges`](../testdata/list-edges),
then four pages for events and fields: what vcsr adds
([`form-edges`](../testdata/form-edges)), what a field shows while someone types
([`typing-edges`](../testdata/typing-edges)), and what the browser does by itself, with
fields ([`user-edges`](../testdata/user-edges)) and with buttons, labels and the Tab key
([`control-edges`](../testdata/control-edges)); and, for components inside components,
[`component-edges`](../testdata/component-edges); for the pages of an app,
[`route-edges`](../testdata/route-edges); and an app that uses the standard library of V,
[`library`](../testdata/library).

New examples land with the roadmap features they demonstrate, each with a
screenshot in its README taken by
[`tools/browser-smoke/example.mjs`](../tools/browser-smoke/example.mjs).

## The shape of every app

A component is a **file triplet** sharing a basename (see
[docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md)):

- `name.v` — logic: a `@[vcsr.Component]` struct, its signal fields, event handlers
  and computed methods. **No `view()`/`style()`**: vcsr generates those.
- `name.html` — the template in vcsr's dialect. What works today is listed in
  [docs/REVIEW-2026-10.md](../docs/REVIEW-2026-10.md#what-renders-today).
- `name.css` — plain CSS, scoped to the component and added to the page by
  its first view (see [styling](styling)).

vcsr parses the `.html`/`.css` with its own parsers (**no V compiler changes**)
and emits `name.gen.v`: plain V implementing `view()`/`style()`, which stock `v`
compiles. Reactivity is fine-grained signals: a write updates only the slot
nodes that read it.

An example's `index.html` is its page: vcsr writes a plain one for an app that has none. What
starts the app is not there, because vcsr writes that too, except in [styling](styling),
whose page starts with two components.
