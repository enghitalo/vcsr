# Example: counter

The smallest vcsr app: one component written as a **file triplet** (V logic, an
HTML template, CSS), compiled by vcsr to plain V, then by V + clang to a
browser `core.wasm`. The page ships an empty `<div id="app">`; the wasm module
builds the UI and, on each click, patches only the two text nodes that change.

![The counter after three clicks: count 3, double 6](screenshot.png)

## Run it

```sh
vcsr build examples/counter     # compile src/ → examples/counter/dist
vcsr serve examples/counter     # then open http://localhost:3000
```

`vcsr build` needs a [wasi-sdk](https://github.com/WebAssembly/wasi-sdk)
(`WASI_SDK`, default `/opt/wasi-sdk`). With `--release` the module is 57 KB, and 20 KB
with brotli. To check it in Chrome and refresh the screenshot: `make screenshots`.

## Files

| File | What it is |
|---|---|
| [src/counter.v](src/counter.v) | **logic**: the `Counter` struct — a `count` signal, the `inc` handler, the `doubled` computed |
| [src/counter.html](src/counter.html) | **template**: `{{ count }}`, `{{ doubled }}`, `@click="inc"` |
| [src/counter.css](src/counter.css) | **styles**, scoped to the component (see [styling](../styling)) |
| [src/counter_test.v](src/counter_test.v) | drives the generated `view()` natively (`make test`) |
| [index.html](index.html) | the page, which is vcsr's default one if the app has none |
| [check.mjs](check.mjs) | the browser check: 0/0 → click → 1/2 → 3/6 |

There is no code that starts the app: vcsr writes it (`src/entry.gen_d_wasm_browser.v`, a
`boot()` that puts the component in `#app`). V compiles a file whose name ends like that for
the browser alone.

## What vcsr generates

`vcsr gen examples/counter/src` (which `vcsr build` and `make test` run for you)
writes `src/counter.gen.v` — plain V, no compiler builtins:

```v
const __counter_tpl = runtime.Template{
	html:  '<main class="counter" data-s-fc0f33c3><h1 data-s-fc0f33c3></h1><p class="muted" data-s-fc0f33c3>double <span data-s-fc0f33c3></span></p><button data-s-fc0f33c3>+1</button></main>'
	slots: [
		runtime.SlotDesc{ kind: .text, path: [0] },                 // <h1>     ← count
		runtime.SlotDesc{ kind: .text, path: [1, 0] },              // <span>   ← doubled
		runtime.SlotDesc{ kind: .event, path: [2], name: 'click' }, // <button> → inc
	]
	css:   '.counter[data-s-fc0f33c3]{display: grid; …}.muted[data-s-fc0f33c3]{…}button[data-s-fc0f33c3]{…}'
}

fn counter_slot0_get(ctxp voidptr) string {
	mut c := unsafe { &Counter(ctxp) }
	return runtime.to_str(c.count.get())
}
// … one top-level helper per slot …

pub fn (mut c Counter) view() runtime.View {
	mut ins := __counter_tpl.instance()
	runtime.bind_text_ctx(mut ins, 0, voidptr(&c), counter_slot0_get)
	runtime.bind_text_ctx(mut ins, 1, voidptr(&c), counter_slot1_get)
	runtime.bind_event_ctx(mut ins, 2, voidptr(&c), counter_slot2_evt)
	return ins.view()
}
```

The HTML string is the static skeleton, embedded in the wasm data segment; the
host parses it once and clones it. Every element carries the component's scope
attribute, which its scoped `css` requires; the first view adds that CSS to the
page. The slot table says which node each binding
patches. Bindings are a top-level fn plus a context pointer, because V 0.5.3 has no
functions that capture on wasm.
