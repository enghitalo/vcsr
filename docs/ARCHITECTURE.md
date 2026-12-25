# How vcsr works, and why so

For who works on vcsr, or wants to know what is under a page of it. To write components, see
[COMPONENTS.md](COMPONENTS.md).

## vcsr does not change V

The first rule: vcsr works with the V that everybody has. It can't add a `$html(…)` to the
language, so it is a program that runs before `v`: it reads the templates and styles with its
own parsers, and writes plain V.

- There is no fork to maintain: a newer V is a newer V.
- Templates and styles are files of a language that editors know, and not strings in V.
- What it writes (`counter.gen.v`) can be read, compared and debugged as any V.

## From a component to a page

```
 counter.html ─ parser ─▶ tree ─ slots ─▶ skeleton + slots ┐
 counter.v    ─ component (reads the struct, checks) ──────┼─▶ counter.gen.v ┐
 counter.css  ─ css (scopes it) ───────────────────────────┘                 │
 app.json     ─ router ────────────▶ component Routes ─────▶ routes.gen.v  ──┤
                                     component that starts ─▶ entry.gen…v  ──┤
                                                                             ▼
        dist/ ◀─ bundle ─ core.wasm ◀─ clang of a wasi-sdk ─ C ◀─ v ─ all the V of src/
```

| Folder | What it does | Its tests |
|---|---|---|
| [parser](../parser), [ast](../ast) | a template to a tree, with the errors and their lines | [phase 01](../tests/phase_01_template_parser_test.v) |
| [slots](../slots) | the tree to what never changes (the skeleton) and what does (the slots) | [phase 02](../tests/phase_02_slot_extraction_test.v) |
| [lexer](../lexer) | the V in a template: where it ends, which names it reads | [phase 03](../tests/phase_03_expressions_test.v) |
| [component](../component) | the struct of a component, what its template may say of it, the V that comes out, the entry | [phase 04](../tests/phase_04_component_model_test.v), [19](../tests/phase_19_child_components_test.v), [21](../tests/phase_21_routes_test.v) |
| [css](../css) | styles for one component | [phase 05](../tests/phase_05_scoped_css_test.v) |
| [router](../router) | which route has an address; in a page, its links and its history | [phase 21](../tests/phase_21_routes_test.v) |
| [toolchain](../toolchain) | `app.json`; V to C, C to wasm | [phase 07](../tests/phase_07_wasm_module_test.v), [20](../tests/phase_20_build_from_source_test.v) |
| [bundle](../bundle) | the `dist/`: hashes, compression, the page, the manifest | [phase 08](../tests/phase_08_bundle_emit_test.v), [09](../tests/phase_09_vanilla_manifest_test.v) |
| [serve](../serve) | `vcsr serve`, with vanilla | [phase 09](../tests/phase_09_vanilla_manifest_test.v) |
| the V files at the root | what an app imports as `vcsr`: signals, props, emitters, events | [phase 12](../tests/phase_12_runtime_signals_test.v) |
| [runtime](../runtime) | what the generated V calls: templates, bindings, lists, forms. It has two pages to work on: that of the browser, and a mock one for native tests | [phase 14](../tests/phase_14_runtime_engine_test.v), [17](../tests/phase_17_runtime_list_test.v), [18](../tests/phase_18_runtime_events_test.v) |
| [cmd/vcsr](../cmd/vcsr) | the commands, which only call the others | |

V picks between the two pages by the name of a file: one that ends in `_d_wasm_browser.v` is
compiled for the browser alone, and one in `_notd_wasm_browser.v` for all else. An app can do
the same.

## Rendering: clone, then patch

To make a page element by element is a call to the browser for each. So a template becomes two
things:

1. **the skeleton**: its HTML, without what can change. It is a constant, so it is in the
   module as it is;
2. **the slots**: the way to each place that can change, from the root, and what it is (a
   text, an attribute, an event, a field, a condition, a list, a component).

For `<section><h1>{{ count }}</h1><button @click="inc">+1</button></section>`:

```v
const __counter_tpl = runtime.Template{
	html:  '<section><h1></h1><button>+1</button></section>'
	slots: [
		runtime.SlotDesc{ kind: .text, path: [0] },                 // <h1>
		runtime.SlotDesc{ kind: .event, path: [1], name: 'click' }, // <button>
	]
}
```

The page parses the skeleton once, into a `<template>`. Each view is one clone of it, and one
call for each slot to find its node. From then on, only what changes goes across. lit-html and
Solid work like that too. ([The counter](../examples/counter/README.md#what-vcsr-generates)
has more of what is generated, and [COMPONENTS.md](COMPONENTS.md#8-what-vcsr-makes-of-it)
that of a component in another.)

What comes and goes, like the branch of an `@if`, the row of an `@for` or a component, has a
comment (`<!---->`) to mark its place, and is a clone of its own, put before it.

## Signals: no virtual DOM

A `Signal[T]` is a value and the effects that read it. An effect is a function that runs again
when something that it read changes: the text of a slot is one, and so is the condition of an
`@if`.

- **Reading is what makes it follow.** `get()` in an effect notes the effect down, each time
  that it runs. So one that did not read a signal this time does not follow it.
- **A write runs those that follow**, each once, in the order that they were made, and what
  only computes before what changes the page. There is no tree to make again and compare.
- **What a view holds goes with it**: its effects, its listeners and its nodes.

An effect that never settles, as it writes what it reads, is stopped, and says so.

[signal.v](../signal.v) is all of it.

## The way to the page

A WebAssembly module can touch nothing of a page: all that it can call is what the page gives
it as it starts. That can be a few functions that can do anything (`get`, `set` and `call` on
a value of JavaScript, as Go has), or one for each thing that is done.

vcsr has the second, 25 functions: clone this template, set the text of this node, wait for
this event. A view does few kinds of things, all the time, so each is one call with a number
and a text, where the first way takes three. What it does not give is the rest of the browser.
[WASM.md](WASM.md) goes through them.

## One module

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

## What comes out

A `dist/` of files that do not change, which any server can send: [SERVING.md](SERVING.md).
The same sources give the same bytes, so a file whose name has a hash can be kept for good.
