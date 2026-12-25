# Architecture: a standalone compiler, no V changes

A hard constraint shapes this whole project: **vcsr must not modify the V
compiler or its repository.** That rules out language-level magic like comptime
builtins (`$vui`, `$css`). Instead, vcsr is a **standalone source generator**
that runs *before* `v`, with its own parsers, and emits **plain V** that the
stock V compiler turns into WASM.

```
  your sources                vcsr (standalone)                stock toolchain
  ────────────                ─────────────────                ───────────────
  counter.v   (logic)   ┐
  counter.html (template)├──▶  parse .html + .css   ──▶  counter.gen.v  ──▶  v -cc clang ──▶  *.wasm
  counter.css (styles)  ┘     resolve refs, codegen      (plain V)            (→ WASI SDK)
```

Nothing in this pipeline patches V. vcsr is "just" a code generator + a runtime
library written in ordinary V.

> **On the compile step.** The "stock toolchain" box is `v -cc clang` feeding the
> [WASI SDK](https://github.com/WebAssembly/wasi-sdk) (`clang --target=wasm32-wasip1`),
> **not** `v -b wasm`. As of V `130caaf` (2026-06), the native `-b wasm` backend
> still can't compile the runtime — `vlib/v/gen/wasm/gen.v` errors `wasm backend
> does not support dynamic arrays`. The C→clang route compiles V's full language +
> stdlib (with `-gc none` + a small WASI shim). What the module and the page then ask
> of each other is in [WASM-ABI.md](WASM-ABI.md); all three V→WASM routes are
> measured feature-by-feature in [WASM-PATHS-ANALYSIS.md](WASM-PATHS-ANALYSIS.md).

## Why not `$vui` / `$css`?

Those would have to be **compiler builtins** (comptime functions baked into V),
which means changing the V repository. We won't. So templates and styles can't
be magic strings the compiler understands — they are **separate files** that
*vcsr's own parsers* read, exactly the parsers the phase-01/02/05 specs describe.
This is strictly better for the goal: the V toolchain stays untouched and
upgradable, and the template/style languages evolve in vcsr, not in V.

## Components are a file triplet (by basename)

A component is up to three co-located files sharing a basename:

```
counter/
├── counter.v      # @[vcsr.Component] struct + state (signals) + handlers/lifecycle
├── counter.html   # the template (vcsr's HTML dialect)
└── counter.css    # scoped styles (optional)
```

- `counter.v` holds only **logic**: the `@[vcsr.Component]` struct, its signal
  fields, event handlers, and lifecycle hooks (`on_mount`, …). It does **not**
  contain `view()` or `style()` — vcsr generates those.
- `counter.html` is the template. Identifiers in it resolve in the component's
  scope: `{{ count }}` reads the struct's `count` field; `@click="inc"` binds the
  struct's `inc` method.
- `counter.css` is plain CSS; vcsr scopes it to the component at build time.

`@[vcsr.Component]` is an ordinary V struct attribute, declared by the `vcsr`
module (no compiler support needed); vcsr finds a component's struct by it, and
pairs the file with the `.html`/`.css` of the same basename. `@[component]`, the
name it had before, is still read, but V refuses an attribute that nothing
declares.

## The template dialect (parsed by vcsr, not V)

| Feature | Syntax (in `.html`) |
|---|---|
| Interpolation | `{{ expr }}` |
| Attribute | `:href="url"`; a boolean one is there or not: `:disabled="!ready"` |
| Event | `@click="handler"` / `@click="count.set(0)"`; `$event` is what happened (a `vcsr.DomEvent`) |
| Event modifiers | `@submit.prevent`, `.stop`, `.once`, `.self`; keys: `@keydown.enter`, `@click.ctrl` |
| Two-way bind | `@bind="signal"` on any form field, in the signal's type (string, number, bool, enum) |
| Conditional | `@if="cond"`, then `@else-if="cond"` / `@else` on the next siblings |
| List | `@for="item in items"`, or `@for="(i, item) in items"` with the index, + `:key="item.id"` |
| Dynamic class | `class:done="item.done"` |
| Component | `<Stars label="Quality" :value="track.stars" @rated="rate(track.id, $event)" />`: the fields of its struct (see [COMPONENTS.md](COMPONENTS.md)) |
| Page of the address | `<Routes />`, by the routes in `app.json` (see [examples/router](../examples/router)) |

All identifiers resolve against the component struct (the implicit `self`), and a mistake
is a build error with the line of the template. vcsr says what it can tell from the logic
file: a name that is no field or method, a `@bind` to what is not a signal or to a signal
that no field can write, a condition that is not a `bool`, a handler that needs arguments.
Where it cannot tell a type (the struct is in another file, or the expression is a longer
one), V does, when it compiles the generated file.

V takes a type of the app for another module's if both have the same name: 0.5.3 stops with
an error, and its master may build a page that shows the wrong thing. So what a signal, a
prop or a list holds cannot have the name of a type of vcsr's. The ones an app is likely to use are `App`, `Attr`, `Binding`,
`Block`, `Cleanup`, `Component`, `Cond`, `DomEvent`, `Each`, `Effect`, `Emitter`, `Hooks`,
`Instance`, `Listener`, `Loop`, `Node`, `Owned`, `Parser`, `Prop`, `Signal`, `Template`, `Tree` and
`View`.

## What vcsr generates (plain V, no builtins)

For `counter.v` + `counter.html` + `counter.css`, vcsr emits `counter.gen.v` in
the same module. In short (the [counter](../examples/counter/README.md#what-vcsr-generates)
has more of it, and `vcsr gen examples/counter/src` writes it):

```v
const __counter_tpl = runtime.Template{
	html:  '<main class="counter" data-s-fc0f33c3><h1 data-s-fc0f33c3></h1>…</main>' // what does not change
	slots: [
		runtime.SlotDesc{ kind: .text, path: [0] }, // the way to the <h1>
		// …
	]
	css:   '.counter[data-s-fc0f33c3]{display: grid; …}'
}

fn counter_slot0_get(ctxp voidptr) string { // {{ count }}
	mut c := unsafe { &Counter(ctxp) }
	return runtime.to_str(c.count.get())
}

pub fn (mut c Counter) view() runtime.View {
	mut ins := __counter_tpl.instance()
	runtime.bind_text_ctx(mut ins, 0, voidptr(&c), counter_slot0_get)
	// …
	return ins.view()
}
```

Key properties the phase-04 spec pins down:

- The generated file is **plain V**: it contains no `$vui`, no `$css`, no
  compiler builtins — only normal V plus an `import` of the vcsr runtime library.
- The runtime (`vcsr.runtime`) is itself plain V, over the functions of the page in
  `runtime/vcsr_host.h`; see [WASM-ABI.md](WASM-ABI.md).
- The embedded HTML skeleton + slot table is exactly the clone-and-patch model
  from [DESIGN.md](DESIGN.md) — registered once as a native `<template>`, cloned
  per instance, slots patched by signals.

## Build flow

```sh
vcsr build <app>                # 1) pair each .v of <app>/src with its .html/.css (component/)
                                # 2) parse templates/styles, check the references
                                # 3) write *.gen.v (plain V), and the entry that starts the page
                                # 4) stock `v` compiles it all to C, and the clang of a wasi-sdk
                                #    that to core.wasm (toolchain/)
                                # 5) bundle: hashing, compression, the page (bundle/)
```

Steps 1–3 are pure vcsr (parsers + codegen). Step 4 runs an
**unmodified** `v`. That separation is the whole point: vcsr can do everything a
modern frontend compiler does without a single change to the V language.

## Consequences

- **No V fork to maintain.** Upgrade V freely; vcsr only depends on the stock
  `v` accepting normal V and emitting C, which the WASI SDK compiles (the native
  `-b wasm` backend isn't ready; see the note above).
- **`.html`/`.css` get real tooling.** Because they're real files in known
  languages, editors give syntax highlighting, formatters, and linters for free —
  something inline `$vui('…')` strings never get.
- **The dialect evolves in vcsr.** New template features ship in the vcsr parser,
  not in a V release.
- **Codegen is inspectable.** `*.gen.v` is readable plain V you can open, diff
  and debug.
