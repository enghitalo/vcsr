# What works

The one place that says so. Every ✅ is asserted in Chrome by `make examples`, on a release
that V and clang compiled, and all but the styles by `make test` too, on the mock DOM that
vcsr has for native tests. Where a fixture has a `renders.txt`, the two have to give the same
HTML after each step. CI does both for every pull request, and each day with the newest V.

Chrome is the only browser that has been tried.

## Templates

| | | seen in |
|---|---|---|
| `{{ expr }}`: any V expression, alone or with text and elements around it | ✅ | [template-basics](../examples/template-basics), [template-edges](../testdata/template-edges) |
| methods with no arguments as values (`{{ doubled }}`) | ✅ | [counter](../examples/counter) |
| void elements, character references, `<pre>`, `<textarea>`, whitespace between lines | ✅ | [template-basics](../examples/template-basics), [template-edges](../testdata/template-edges) |
| SVG and MathML | ✅ | [template-edges](../testdata/template-edges), [component-edges](../testdata/component-edges) |
| `:attr="expr"`; `:disabled` and the like are there or not | ✅ | [forms](../examples/forms) |
| `class:name="cond"`, `:class` beside a `class` | ✅ | [styling](../examples/styling) |
| `@if`, `@else-if`, `@else` | ✅ | [conditional](../examples/conditional) |
| `@for`, with the index, by `:key` | ✅ | [todo](../examples/todo), [list-edges](../testdata/list-edges) |
| a `<tr>` right in a `<table>`, for which a browser adds a `<tbody>` | ❌ | write the `<tbody>` ([#34](https://github.com/enghitalo/vcsr/issues/34)) |

## Events and forms

| | | seen in |
|---|---|---|
| `@click="method"`, `method(args)`, any V statement | ✅ | [todo](../examples/todo) |
| `$event`: the value, the key, the keys that are held | ✅ | [forms](../examples/forms), [form-edges](../testdata/form-edges) |
| `.prevent`, `.stop`, `.once`, `.self`; keys, as in `@keydown.enter` and `@click.ctrl` | ✅ | [forms](../examples/forms), [form-edges](../testdata/form-edges) |
| `@bind` on every kind of field, in the type of its signal: string, number, bool, enum | ✅ | [forms](../examples/forms) |
| what a person is typing stays as they typed it | ✅ | [typing-edges](../testdata/typing-edges) |
| what the browser does by itself: labels, the Tab key, a form that is reset | ✅ | [user-edges](../testdata/user-edges), [control-edges](../testdata/control-edges) |
| the files of an `<input type="file">` | ❌ | a component can't read them |

## Components

| | | seen in |
|---|---|---|
| values, `Prop`, `&Signal` and `Emitter` fields, checked when it is built | ✅ | [components](../examples/components), [component-edges](../testdata/component-edges) |
| a component as a row, a branch, all of a template, inside itself | ✅ | [component-edges](../testdata/component-edges) |
| `on_mount()`, `on_destroy()` | ✅ | [components](../examples/components), [component-edges](../testdata/component-edges) |
| styles for the component alone, with `@media` and `@keyframes` | ✅ | [styling](../examples/styling) |
| content for a component (`<Card>…</Card>`) | ❌ | an error with the line |
| a component of another folder, or chosen by a value | ❌ | the ones beside it; a chain of `@if` |

## Apps

| | | seen in |
|---|---|---|
| one page, with nothing to write around the components | ✅ | every example |
| several pages: parameters, the query, links, the history, a page for all else | ✅ | [router](../examples/router), [route-edges](../testdata/route-edges) |
| V's library: text, numbers, JSON, hashes, the clock, random numbers, the console | ✅ | [library](../testdata/library) |
| a page that the app starts itself, with a `boot` of its own | ✅ | [styling](../examples/styling) |
| `fetch`, timers, `localStorage`, the clipboard, the title of the page | ❌ | [what that needs](WASM.md#what-is-not-there-the-rest-of-the-browser) |
| threads, waiting, files, sockets | ❌ | a page has none to give: V gets an error |
| memory that is given back | ❌ | it stays until the page is closed |
| functions that capture | ❌ | an error of the build with V 0.5.3; 256 of each type with a newer V |

## What it was tried with

| | |
|---|---|
| V | the commit in [.v-version](../.v-version) for each pull request, and the newest one each day |
| wasi-sdk | 34 (clang 23) |
| vanilla | the commit in the [workflow](../.github/workflows/ci.yml), and the newest one each day |
| Node | 24 |
| Chrome | the one of GitHub's `ubuntu-24.04` |
| system | Linux, x86-64 |

V takes a type of the app for another module's if both have the same name: 0.5.3 stops with
an error, and its master may build a page that shows the wrong thing. So what a signal, a
prop or a list holds cannot have the name of a type of vcsr's. The ones an app is likely to use are `Attr`, `Binding`, `Block`, `Cleanup`,
`Component`, `Cond`, `DomEvent`, `Each`, `Effect`, `Emitter`, `Hooks`, `Instance`,
`Listener`, `Loop`, `Node`, `Owned`, `Pages`, `Parser`, `Prop`, `Route`, `Signal`,
`Template`, `Tree`, `View` and `Visit`.
