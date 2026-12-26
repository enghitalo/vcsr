# What of the browser a component can use

What a component can reach of the page it runs in, as seen in Chrome with modules that
`vcsr build` made. (How a module can reach the rest is in
[WASM-PATHS-ANALYSIS.md](WASM-PATHS-ANALYSIS.md) §5.)

| | Today | How |
|---|---|---|
| Elements, text, attributes, classes, styles | ✅ | the template: the module holds nodes by number, and `runtime/vcsr_host.js` changes them |
| Events, with what happened | ✅ | `@click="…"`, `$event` (a `vcsr.DomEvent`), modifiers and keys ([forms](../examples/forms)) |
| Form fields, both ways | ✅ | `@bind` ([forms](../examples/forms)) |
| The clock | ✅ | V's `time`: `time.now()` is in UTC, as the module does not know the zone |
| Random numbers | ✅ | V's `rand`, and `crypto.rand` for secrets |
| The console | ✅ | `println`, and `eprintln` for errors |
| V's library: text, numbers, JSON, hashes… | ✅ | it is compiled with the app ([testdata/library](../testdata/library)) |
| Functions of the app, for a script of the page | ✅ | `@[export: 'name']`, on the object that `boot()` gives (`vcsr wasm`, with a page of your own) |
| The address of the page, its history, links | ✅ | routes in `app.json`, and `vcsr.router`: `path()`, `query('q')`, `visit(…)`, `back()` ([router](../examples/router)) |
| `localStorage`, the clipboard, the title of the page | ❌ | there is no way for a component to call a function of the browser |
| `fetch`, timers, `requestAnimationFrame`, `WebSocket`, IndexedDB | ❌ | the same, and they answer later: they need a way back in |
| Threads, waiting, files | ❌ | a page has none of them to give: V gets an error |
| Sockets | ❌ | what uses `net` does not compile |

## What the ❌ of the browser's own functions need

1. **A way out:** functions that the module imports, and `vcsr_host.js` provides, for V to
   call. The events and the nodes go that way already (`runtime/vcsr_host.h`).
2. **A way back:** what answers later calls the module again when it does. An event does that:
   the module gives the host a number for each listener, and the host calls `dispatch` with
   it. A `fetch` can do the same.

`js_ffi.v` and `webapi_mock.v` have an interface for both, made for the native mock
(`global().get('localStorage').call('getItem', …)`, tested in
[phase 16](../tests/phase_16_runtime_webapi_test.v)). Nothing of it runs in a browser yet.

[testdata/dashboard-app](../testdata/dashboard-app) shows that the way back works: its module
is written in C, with a loader of its own, and it uses `fetch` and `localStorage`.
