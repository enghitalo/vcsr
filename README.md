# vcsr — a high-performance CSR compiler for V

> **Status:** `vcsr build` compiles a folder of components to a page that runs in the
> browser. The [examples](examples) are built and checked in Chrome that way, and
> [docs/ROADMAP.md](docs/ROADMAP.md) says what is next: CI, one set of docs.
> V's own wasm backend can't compile the runtime, so the way there is V → C → clang
> ([docs/WASM-PATHS-ANALYSIS.md](docs/WASM-PATHS-ANALYSIS.md)).

`vcsr` compiles V UI components into a **fully client-side rendered (CSR)**
bundle that paints and updates entirely in the browser — no server round-trip to
mutate the DOM — and that is designed to be **served by
[vanilla](https://github.com/enghitalo/vanilla)**, the high-performance V HTTP
server.

It rests on three design ideas (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
and [docs/DESIGN.md](docs/DESIGN.md)):

- **Standalone compiler — no V changes.** vcsr never modifies the V compiler.
  It is a source generator with its own `.html`/`.css` parsers that emits **plain
  V**, which the stock `v` then compiles to WASM — today via `v -cc clang` + the
  WASI SDK, since V's native `-b wasm` backend can't yet compile the runtime. (So
  there are no `$vui`/`$css` comptime builtins — those would require forking V.)
- **A small contract with the page** — a module can't touch the DOM, so it asks
  the page to, with one function for each thing that a view does: clone this
  template, set the text of this node ([docs/WASM-ABI.md](docs/WASM-ABI.md)).
  Reactivity and components are plain V over those 25 functions.
- **An embedded-HTML, clone-and-patch rendering model** — templates are compiled
  to a static HTML skeleton (embedded in the WASM data segment) plus a slot
  table, registered once as a native `<template>`, cloned per instance, and
  patched surgically by fine-grained signals (no Virtual DOM).

### Components are a file triplet (no inline magic strings)

A component is up to three co-located files sharing a basename — logic, template,
styles in **separate files**, parsed by vcsr:

```
counter/
├── counter.v      # @[vcsr.Component] struct + signals + handlers (logic only)
├── counter.html   # the template: {{ count }}, @click="inc", @for/@if/@bind …
└── counter.css    # scoped styles
```

vcsr pairs them, resolves the template's references against the struct, and
generates `counter.gen.v` (plain V implementing `view()`/`style()`). See
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), and
[docs/COMPONENTS.md](docs/COMPONENTS.md) for the component model — PascalCase
references, props and events, and what a component costs.

## Why pair a CSR compiler with vanilla?

`vanilla` is a lock-free, copy-free, `SO_REUSEPORT`, epoll/io_uring server. A CSR
bundle is the *ideal* payload for it: a handful of **static, content-hashed,
precompressed** files (`index.html`, `app.js`, `*.wasm`, `app.css`). There is no
per-request server rendering — the server's job is to ship immutable bytes as
fast as the kernel allows (ETag, `sendfile`, brotli), which is exactly what
vanilla is built for. `vcsr` emits that `dist/`; vanilla's
`static_assets` module serves it with the correct `Content-Type`,
`Content-Encoding`, `Cache-Control`, and SPA-fallback behavior — derived from the
filenames, so vanilla never has to render anything per request.

> Serving a CSR/WASM bundle needs a few things a bare file server doesn't
> (notably `application/wasm`, precompressed-asset negotiation, immutable caching,
> and SPA fallback). vanilla now ships exactly that as `static_assets`
> ([issue #19](https://github.com/enghitalo/vanilla/issues/19), implemented in
> [50df944](https://github.com/enghitalo/vanilla/commit/50df94495be7bad95dc5cbc6e6be7fe53dd7fcb7)),
> so vcsr just emits a `dist/` it serves — see
> [docs/VANILLA-STATIC-ASSETS.md](docs/VANILLA-STATIC-ASSETS.md).

## The performance thesis (what makes it fast)

| Decision | Why it's the fast path |
|---|---|
| **Embedded HTML in the WASM data segment** | the browser's native parser builds each subtree in one call; no `createElement`-per-node FFI |
| **`<template>` registered once + `cloneNode`** | per-instance render is a native clone, not N boundary crossings |
| **Fine-grained signals, no Virtual DOM** | a write updates only the exact slot nodes that read it — O(dependents), no diff |
| **DOM nodes are numbers** | a node crosses the boundary as its place in a list of the page, never serialized through linear memory |
| **One module for all the pages** | going to another page asks the server for nothing; a page adds about 5 KB to the module, a tenth of that with brotli ([measured](docs/DESIGN.md#4-one-module)) |
| **Static, hashed, brotli'd output** | vanilla serves immutable bytes with `sendfile`/ETag; nothing is rendered per request |

See [docs/DESIGN.md](docs/DESIGN.md) for the rendering mechanism.

## Compiler pipeline

```
  component triplet:  name.v (logic) + name.html (template) + name.css (styles)
        │
        ▼
 ┌──────────────────────────────────────────────────────────────┐
 │ 1 parse      .html template → AST                  (phase 01)  │
 │ 2 slots      AST → static HTML skeleton + slot table (phase 02)│
 │ 3 bind       slots → reactive binding code         (phase 03)  │
 │ 4 component  pair .v/.html/.css, resolve refs,                 │
 │              EMIT PLAIN V (name.gen.v)             (phase 04)  │
 │ 5 css        parse .css → scope it to the component (phase 05) │
 │ 6 router     routes of app.json → the pages        (phase 21)  │
 │ 7 wasm       v (to C) + clang of a wasi-sdk        (phase 07)  │
 │ 8 bundle     dist/: page, hashes, brotli, manifest (phase 08)  │
 └──────────────────────────────────────────────────────────────┘
        │
        ▼
  dist/  ──────────────▶  served by vanilla's static_assets
```

Steps 1–5 are pure vcsr (parsers + codegen → plain V). Step 7 runs an
**unmodified** `v`, which writes C, and the clang of a
[wasi-sdk](https://github.com/WebAssembly/wasi-sdk), because V's native `-b wasm`
backend can't yet compile the runtime (it still errors on dynamic arrays). vcsr
never patches the V compiler — see
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). The three V→WASM routes (native
`-b wasm`, V→clang, pure clang) are measured feature-by-feature against the browser
baseline in
[docs/WASM-PATHS-ANALYSIS.md](docs/WASM-PATHS-ANALYSIS.md).

## Output layout (`dist/`)

```
dist/
├── index.html              the page: yours, or one with a <div id="app">; it loads app.js
├── app.[hash].js           the browser side of the module (runtime/vcsr_host.js), which starts it
├── core.[hash].wasm        the app: V's runtime, vcsr's, and the components
├── app.[hash].css          the global styles of src/ (a component's own are in the module)
├── *.br / *.gz             precompressed siblings of each text/wasm asset (with --release)
└── manifest.json           what each of them is, for a program that deploys them
```

Every asset except `index.html` is content-hashed; `index.html` is tiny and
unhashed, so deploys flip atomically by swapping it. vanilla's `static_assets`
derives `Content-Type`/`Cache-Control`/encoding from the filenames + the
`*.[hash].*` glob (immutable for hashed assets, `no-cache` for `index.html`) — it
does not read `manifest.json`. That is for whoever puts the files on another server: the
type of each, whether it can be kept for good, its `integrity`, and the routes of the app.

## CLI

An app is a folder whose `src/` has components:

```sh
vcsr build <app> [--release]      # compile src/ to a page in <app>/dist
vcsr serve <app> [--port N]       # serve it with the vanilla HTTP server
```

That is all it takes: a page that starts with the component that no other uses (or the one
called `App`), in an `index.html` that vcsr writes if the app has none. It needs a
[wasi-sdk](https://github.com/WebAssembly/wasi-sdk/releases) at `/opt/wasi-sdk`, or where
`WASI_SDK` says. A quick build takes a second or two and keeps the names of functions;
`--release` makes the module small (57 KB for the counter, 20 KB with brotli).

An app of several pages has an `app.json` beside `src/` that says which component each
address shows (`{"path": "/recipes/:id", "component": "Recipe"}`), and `<Routes />` where they
go. Links are plain `<a href="…">`: [examples/router](examples/router) has it all.

`vcsr gen` only writes the V of the components, and `vcsr wasm` compiles them for a page of
your own. See [cmd/vcsr/README.md](cmd/vcsr/README.md).

### What V can do there

The language and most of its library work as they do anywhere: maps, interfaces, sum types,
`json2`, `regex`, `math.big`, `crypto.sha256`… ([testdata/library](testdata/library) is a
page of them, checked in Chrome). `time.now()` is the browser's clock, in UTC, `rand` starts
from it, `crypto.rand` gets its bytes from the browser, and `println` writes to its console.

What a page does not give a program:

- **Threads** (`spawn`, a channel that waits), waiting (`time.sleep` returns at once), files
  and sockets. They compile, and are errors when the program gets there.
- **The browser's own functions**, like `fetch` and `localStorage`: a component can't call
  them yet ([docs/WEB-API-SUPPORT.md](docs/WEB-API-SUPPORT.md)).
- **A function that captures** (`fn [x] () { … }`, or a method as a value): with V 0.5.3 it is
  an error of the build. A newer V has room for 256 of each type, and nothing gives one back,
  so a handler that makes one each time it runs comes to an end.
- **Memory back.** The module has no garbage collector, so what V allocates stays until the
  page is closed.

## Examples

Each of the [examples](examples) is an app to build and open, with its screenshot:
[counter](examples/counter), the smallest; [template-basics](examples/template-basics),
[styling](examples/styling), [conditional](examples/conditional), [todo](examples/todo),
[forms](examples/forms), [components](examples/components) and [router](examples/router) show
a part of vcsr each.

[examples/serve-with-vanilla](examples/serve-with-vanilla) is a server of your own for the
`dist/` of any of them.

## Serving it with vanilla

`vcsr build` emits a `dist/` bundle; vanilla's `static_assets` module serves
it. The handler is one `respond_into` call — `static_assets.new` reads the bundle once at
boot, precomputes a response for every asset, and shares it lock-free across
workers:

```v
import enghitalo.vanilla.core
import enghitalo.vanilla.http1_1.response
import enghitalo.vanilla.static_assets

// Built once at boot from the dist/ vcsr emitted; immutable afterwards.
const assets = static_assets.new(static_assets.Config{
	root: 'dist'
	// defaults: spa_fallback = 'index.html', immutable_glob = '*.[hash].*',
	//           precompressed = [.br, .gz], sendfile_min_bytes = 256 KiB
}) or { panic(err) }

fn handle(req []u8, mut out []u8, _client_fd int, _worker_state voidptr, mut _event_loop core.EventLoop) core.Step {
	// resolves path → asset, negotiates Accept-Encoding, sets application/wasm +
	// immutable Cache-Control, falls back to index.html for client routes.
	// respond_into uses zero-copy sendfile(2) for large bodies (respond() is the
	// pure-bytes API).
	assets.respond_into(req, mut out) or {
		out << response.tiny_bad_request_response
		return .close
	}
	return .done
}
```

Pass `handle` as `server.ServerConfig.handler` (`import enghitalo.vanilla.server`) — see
[examples/serve-with-vanilla](examples/serve-with-vanilla/main.v).

What `static_assets` guarantees (and what vcsr's `dist/` is built to satisfy):

- `*.wasm` → `Content-Type: application/wasm` (**required** for
  `WebAssembly.instantiateStreaming`).
- `Accept-Encoding: br` / `gzip` → serve the precompressed sibling with
  `Content-Encoding` + `Vary: Accept-Encoding`.
- hashed assets (`*.[hash].*`) → `Cache-Control: public, max-age=31536000,
  immutable`; unhashed `index.html` → `Cache-Control: no-cache`.
- unknown, non-asset path (a client route like `/users/42`) → serve
  `index.html` so deep links and refreshes work (SPA fallback); asset-looking
  404s stay 404.
- ETag/304, Range/206, HEAD, and `../` path-traversal refusal are built in.

vcsr's only job here is emitting filenames + `.br`/`.gz` siblings the module
expects; the integration is documented in
[docs/VANILLA-STATIC-ASSETS.md](docs/VANILLA-STATIC-ASSETS.md).

## Development roadmap & tests

Each part of vcsr has a test file, numbered in the order they were made.

| Phase | File | Goal |
|---|---|---|
| 01 ✅ | [phase_01_template_parser_test.v](tests/phase_01_template_parser_test.v) | parse a `.html` template file → AST (interpolation, events, directives) — **implemented** ([ast/](ast), [parser/](parser)) |
| 02 ✅ | [phase_02_slot_extraction_test.v](tests/phase_02_slot_extraction_test.v) | AST → static skeleton + slot table — **implemented** ([slots/](slots)) |
| 03 ✅ | [phase_03_expressions_test.v](tests/phase_03_expressions_test.v) | the V in a template: which names an expression reads — **implemented** ([lexer/](lexer)) |
| 04 ✅ | [phase_04_component_model_test.v](tests/phase_04_component_model_test.v) | pair `.v`/`.html`/`.css`, resolve refs, **emit plain V** (no builtins) — **implemented** ([component/](component)) |
| 05 ✅ | [phase_05_scoped_css_test.v](tests/phase_05_scoped_css_test.v) | parse a `.css` file → scope it to its component, by attribute — **implemented** ([css/](css)) |
| 07 ✅ | [phase_07_wasm_module_test.v](tests/phase_07_wasm_module_test.v) | the module that V and clang make, run in Node: each call that it makes to the page, and that the page has every one ([docs/WASM-ABI.md](docs/WASM-ABI.md)) — **implemented** ([toolchain/](toolchain), [runtime/](runtime)); needs a wasi-sdk, and says so without one |
| 08 ✅ | [phase_08_bundle_emit_test.v](tests/phase_08_bundle_emit_test.v) | `dist/`: the page, hashes, gzip and brotli, what an earlier build left — **implemented** ([bundle/](bundle)) |
| 09 ✅ | [phase_09_vanilla_manifest_test.v](tests/phase_09_vanilla_manifest_test.v) | the manifest and vanilla's `static_assets` say the same of each file, and `vcsr serve` takes up a new build — **implemented** ([bundle/](bundle), [serve/](serve)) |
| 12 ✅ | [phase_12_runtime_signals_test.v](tests/phase_12_runtime_signals_test.v) | signals and the effects that follow them — **implemented** ([signal.v](signal.v)) |
| 14 ✅ | [phase_14_runtime_engine_test.v](tests/phase_14_runtime_engine_test.v) | a template cloned, its slots bound, `@if` — **implemented** ([runtime/](runtime)) |
| 17 ✅ | [phase_17_runtime_list_test.v](tests/phase_17_runtime_list_test.v) | `@for`: rows that come, go and move — **implemented** ([runtime/list.v](runtime/list.v)) |
| 18 ✅ | [phase_18_runtime_events_test.v](tests/phase_18_runtime_events_test.v) | events and form fields, and the user of the mock DOM — **implemented** ([runtime/](runtime)) |
| 19 ✅ | [phase_19_child_components_test.v](tests/phase_19_child_components_test.v) | components in a template: what goes in and out, their life — **implemented** ([component/child.v](component/child.v), [runtime/child.v](runtime/child.v)) |
| 20 ✅ | [phase_20_build_from_source_test.v](tests/phase_20_build_from_source_test.v) | `vcsr build` from the components of a folder: the entry, V → C → wasm, the page and the server around it — **implemented** ([toolchain/](toolchain), [bundle/](bundle), [serve/](serve)); needs a wasi-sdk, and says so without one |
| 21 ✅ | [phase_21_routes_test.v](tests/phase_21_routes_test.v) | the routes of `app.json`: which one takes an address, the ones that can't work, the component `Routes` that vcsr makes of them — **implemented** ([router/](router), [component/routes.v](component/routes.v)) |

### Building & testing

All modules (`ast`, `parser`, `slots`, `lexer`, `component`, `css`, `router`,
`runtime`, `toolchain`, `bundle`, `serve`) are plain V under the `vcsr` module name. To
resolve `import vcsr.*`, put the repo on V's module path (clone it as `vcsr/`,
or symlink it). The bundle and the server use vanilla, so that has to be there too:

```sh
ln -s "$PWD" ~/.vmodules/vcsr                          # make `import vcsr.*` resolve
v install enghitalo.vanilla                            # the server, and what it knows of files
make test                                              # every phase, and the examples' own tests
```

`tests/`, `cmd/vcsr/` and `examples/serve-with-vanilla/` each carry their own
`v.mod`. That is load-bearing: V resolves imports against the project root of the
program being built, so with the vcsr root as project root, the stdlib
`import runtime` inside `vanilla.core` would bind to vcsr's own `runtime/` module.

`-enable-globals` is needed because the runtime's reactive core (phase 12) keeps
its effect stack in a global — natural for the single-threaded wasm guest it
targets.

Two tests need more than V: phase 07, a wasi-sdk to compile a module and `node` to run it,
and phase 20 the wasi-sdk. `node` also makes the `.br` of a release, as V has no brotli. What is
not there is left out, and the test says so. A `dist/` is what vcsr writes, and is **not**
committed.

### Real-browser validation

`make examples` builds every example, and the pages of edge cases in `testdata/`, with
`vcsr build --release`, and opens each in Chrome: [tools/browser-smoke](tools/browser-smoke)
clicks and types on it, and fails on any error of the page. `make examples RELEASE=` does it
with the quick builds.

## Contributing & engineering guidelines

vcsr is V code; a compiler is a hot loop over bytes. Two guides codify how to
keep it fast, correct, and free of V-compiler dependencies:

- [docs/BEST_PRACTICES.md](docs/BEST_PRACTICES.md) — passes as pure functions,
  emit plain V (no `$`-builtins), zero-copy over the source, deterministic
  output, injection-safe codegen, per-phase testing.
- [docs/V_PERF_TOOLBOX.md](docs/V_PERF_TOOLBOX.md) — reading emitted C, V
  attributes, array flags, allocation facts, and codegen string building.

## Non-goals

- **SSR / hydration** — that's a complementary, separate direction. `vcsr` is
  CSR-first (optionally prerender the landing route only).
- **Being a server** — that's `vanilla`. `vcsr` emits bytes; vanilla serves them.

## License

MIT (concept).
