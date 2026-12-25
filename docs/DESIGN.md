# vcsr design

Why the compiler is as it is: how a module reaches the page, the embedded-HTML render model,
the reactivity model, why an app is one module, and what it leaves to the
[vanilla](https://github.com/enghitalo/vanilla) HTTP server.

## 1. The way to the page: a function for each thing that a view does

WebAssembly is a guest: by default it can touch nothing in the page — no DOM, no
`fetch`, no `console`. All that it can call is what the page gives it as it starts. That can be

- a few functions that can do anything: hold a value of the page, and `get`, `set`, `call` and
  `new` on it. Go's `syscall/js` is that, and the rest is libraries on top;
- a function for each thing that is done.

vcsr has the second, 25 functions that [WASM-ABI.md](WASM-ABI.md) goes through: clone this
template, set the text of this node, wait for this event. A view does few kinds of things, and
does them all the time, so each is one call with a number and a text. In the first way a text
that changes is three: make a value of the text, `set` it, and give the value back. What vcsr's
way does not give is the rest of the browser: a component can't call `fetch` yet
([WEB-API-SUPPORT.md](WEB-API-SUPPORT.md)).

A node of the page is a **number** for the module: its place in a list that the page keeps. A
wasm module can have a reference to it as well (`externref`), but not in its memory, where V
has its structs and arrays, so what V compiles to can't keep one
([why](WASM-PATHS-ANALYSIS.md#externref-on-clang-19--works-only-in-transit)).

## 2. The render model: embedded HTML, clone-and-patch

Building the DOM node-by-node (`createElement`/`appendChild`) costs one
WASM↔host crossing per node — slow for large trees. The browser's native HTML
parser is far faster. So `vcsr` compiles each template into two parts:

1. **A static HTML skeleton** — the markup with dynamic content emptied out.
   This is a string constant, so it ends up **verbatim in the WASM binary's data
   segment** ("the HTML is embedded in the WASM").
2. **A slot table** — where the dynamic holes are (child-index path from the
   clone root), their kind (text/attr/event/bind/cond/list), and the driving
   expression.

For example, a `counter.html` template file (parsed by vcsr — **not** a V
compiler builtin; see [ARCHITECTURE.md](ARCHITECTURE.md)):

```html
<section class="counter"><h1>{{ count }}</h1><button @click="inc">+1</button></section>
```

lowers (in the generated `counter.gen.v`) to:

```v
const _tpl_html  = '<section class="counter"><h1></h1><button>+1</button></section>'
const _tpl_slots = [
    SlotDesc{ kind: .text,  path: [0] },               // <h1> text  <- count
    SlotDesc{ kind: .event, path: [1], name: 'click' },// <button>   <- inc
]
```

At runtime:

1. The skeleton string is handed to the host **once** to build a `<template>`
   (one FFI call; the native parser does the structural work).
2. Each instance is a single native `content.cloneNode(true)` — no per-node FFI.
3. The runtime walks to the slot nodes once (and keeps their numbers) and binds them to
   signals.

So the only boundary crossings are: one parse, N clones, and one patch per
*changed* slot — instead of one per *node*.

This "register a static template once, clone it, patch only the holes" technique
is established (lit-html, Solid's compiled templates). The synthesis here is
doing it from WASM with the blueprints in the **data segment** and the nodes of the
holes as numbers, so a guest language drives a fully client-side UI and only the texts that
change go across.

## 3. Reactivity: fine-grained signals, no Virtual DOM

A `Signal[T]` is a value plus the set of effects that read it. Reading inside an
effect subscribes that effect; writing notifies exactly its subscribers.

```v
mut count := signal(0)
count.get()                 // read  → registers a dependency
count.set(5)                // write → notifies only the subscribed slots
doubled := computed(fn () int { return count.get() * 2 }) // memoized
```

A Virtual DOM recomputes and diffs a tree on every change — O(view size). Signals
build the dependency graph **at compile time** from the template, so a write
updates only the exact slot nodes that read it — O(dependents), no diff, no
per-frame allocation. There is no reconciler in the shipped binary.

## 4. One module

All the pages of an app are in its one `core.wasm`. What they take, in a release of an app
whose pages have a heading, a form, a list, an `@if` and two handlers each:

| Pages | `core.wasm` | with brotli |
|---|---|---|
| 1 | 74 KB | 25 KB |
| 6 | 111 KB | 33 KB |
| 21 | 182 KB | 40 KB |
| 41 | 278 KB | 47 KB |

So a page adds 5 KB, of which half a KB goes over the network (these are alike, and pages that
are not will compress less). The first one is V's runtime and vcsr's, for the most part.

A module for each page, loaded when somebody goes there, would have to share the memory, the
table of functions and the runtime with the first, or a signal could not go from one to the
other. V compiles a whole program at a time, with a runtime of its own, and has no way to
compile a part for another one to load. clang and `wasm-ld` can make such modules
([dynamic linking](https://github.com/WebAssembly/tool-conventions/blob/main/DynamicLinking.md)),
with no help from V on what goes where. For what there is to gain above, vcsr does not try.

## 5. The output, and the vanilla contract

`vcsr build` emits a static, content-hashed, precompressed bundle plus a
`manifest.json`. There is no per-request rendering — the server ships immutable
bytes, which is exactly what vanilla (lock-free, copy-free, `sendfile`, ETag) is
built for.

```
dist/
├── index.html              the page, with an empty <div id="app">
├── app.[hash].js           the browser side of the module, which starts it
├── core.[hash].wasm        the app: V's runtime, vcsr's, and the components with their styles
├── app.[hash].css          the styles of the whole page, if it has any
├── *.br / *.gz             precompressed siblings (in a release)
└── manifest.json           what each file is, for a program that puts them on another server
```

vanilla's `static_assets` module serves this `dist/` directly: it answers
each request with the correct `Content-Type` (notably `application/wasm`,
required for `instantiateStreaming`), `Content-Encoding` (negotiated from
`Accept-Encoding`), `Cache-Control` (immutable for hashed assets, `no-cache` for
`index.html`), and SPA fallback (serve `index.html` for unknown client routes,
but still 404 for asset-looking paths) — all derived from the filenames + the
`*.[hash].*` glob, not from `manifest.json`. The module landed upstream as
[issue #19](https://github.com/enghitalo/vanilla/issues/19); the integration is
documented in [VANILLA-STATIC-ASSETS.md](VANILLA-STATIC-ASSETS.md).
