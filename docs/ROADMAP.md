# vcsr roadmap

The implementation list that follows [REVIEW-2026-10.md](REVIEW-2026-10.md).
Each item lands as its own PR, verified with `make test`, a real wasm build and
a real-browser check. Items marked ★ make something new render; each of those
ships an example under `examples/` whose README shows a screenshot taken by
[`tools/browser-smoke/example.mjs`](../tools/browser-smoke/example.mjs).

## Milestone 1 — one honest pipeline

- [x] **1. One host loader + example runner** ★
  `runtime/vcsr_host.js` becomes the single, vcsr-owned implementation of the
  DOM ABI (rewritten on every `vcsr wasm`); the user's `app.js` shrinks to an
  import. Fix the unconditional `preventDefault()`. Retire the duplicate ABI
  copies (`examples/counter/wasm/app.js`, `dom.mjs`). Add the example runner
  and `make examples`. Counter README gets a screenshot.
- [x] **2. Template language correctness** ★ `examples/template-basics`
  Whitespace policy, `{{ }}`-aware text scanning, void elements, error on
  content after the root, attribute escaping, closing tags for self-closed
  non-void elements, line:col errors; text mixed with interpolations; one
  shared expression lexer for `free_idents` and `qualify`.
- [x] **3. Styles end to end** ★ `examples/styling`
  One scoper (`css.scope`), scoping by attribute so markup and CSS match;
  `style()` is injected once per component on wasm; harden the CSS tokenizer (comments,
  strings, `url()`, at-rules); stop `atomize` from reordering the cascade;
  `class:name` bindings.

## Milestone 2 — rendering features

- [x] **4. `@if` / `@else`** ★ `examples/conditional`
  Anchor-based conditional rendering of the row sub-template, with its own
  slots bound while shown and disposed when hidden; `@else-if` chains.
- [x] **5. `@for` keyed lists** ★ `examples/todo`
  Rows cloned from the row sub-template per item of a `Signal[[]T]`, the loop
  variable (and index) in scope, rows reused by `:key`.
- [x] **6. Events and forms** ★ `examples/forms`
  Modifiers (`.prevent`, `.stop`, key filters like `.enter`), event values,
  `@bind` for checkboxes, selects and numbers.
- [x] **7. Child components** ★ `examples/components`
  `vcsr gen <dir>` over every triplet; a component is a view of its own, given
  values, props, signals and handlers by the fields of its struct; `on_mount()`
  and `on_destroy()`. Merging one-off children into the parent was measured and
  left out ([why](COMPONENTS.md#why-it-is-not-merged-into-the-parent)).

## Milestone 3 — apps

- [x] **8. `vcsr build` from V sources**
  An app is a folder of components: `vcsr build` finds the one that the page starts with,
  writes the entry, compiles it all (`--release` for size), and makes the page around it,
  with the one loader. V's library works there too (`testdata/library`).
- [x] **9. Client-side router** ★ `examples/router`
  Routes from `app.json`, all in one `core.wasm`: vcsr makes a component of them, `Routes`.
  Parameters are props of a page; links, the history and an address that is opened work
  as on any site, and `vcsr.router` is for the V of a component.
- [x] **10. Honest manifest and tests**
  What was only modelled is gone: the link plan, the ABI checks, the chunks of routes, the
  apps with a module made by hand. `manifest.json` says what is true of each file, and
  `make test` runs a module that V and clang compiled ([WASM.md](WASM.md)).

## Milestone 4 — quality

- [x] **11. CI** — GitHub Actions: `v fmt -verify`, `make test`, examples built with wasi-sdk,
  browser checks in Chrome. A pull request uses the V in `.v-version`; a daily run uses the
  newest V and vanilla.
- [x] **12. Docs**
  A README to start with, one page of [what works](STATUS.md), a guide, and one document each for
  how vcsr works, what the module and the page ask of each other, serving, and working on vcsr.
  `make test` builds the app of the README and follows every link.
- [ ] **13. Size** — a release of the counter is 57 KB (20 KB with brotli) since item 8,
  which exports only what the page calls; see what is in it, and what `wasm-opt` adds.
- [ ] **14. Upstream** — report the six V v3 issues from the review (with the
  minimal reproductions), once the maintainer OKs filing them.
