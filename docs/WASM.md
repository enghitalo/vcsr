# The module and the page

An app that `vcsr build` made is two files that work as one: `core.wasm`, which has the
components, V's runtime and vcsr's, and `app.js`, which has the page. The module can't touch
an element: it asks `app.js` to, by number. The first part of this is what they say to each
other, the second [how V gets there](#from-v-to-wasm), and the last [what is not
there](#what-is-not-there-the-rest-of-the-browser).

[`runtime/vcsr_host.h`](../runtime/vcsr_host.h) has each function that the module asks for,
with what it takes, and [`runtime/vcsr_host.js`](../runtime/vcsr_host.js) does them. The two
change together, so this is not a promise to modules that something else made: every build
brings its own `app.js` along.

## The start

`boot(url)`, in `vcsr_host.js`, runs a module:

1. it compiles the module as it arrives (`instantiateStreaming`; from a server that does not
   say `application/wasm`, after it arrived);
2. `_initialize()` prepares the C library, and `_vinit(0, 0)` the globals and constants of V;
3. `boot()`, of the module, makes the first view and puts it on the page. vcsr writes this
   function (`src/entry.gen_d_wasm_browser.v`), unless the app has one of its own;
4. `<html>` gets `data-vcsr="mounted"`, or `data-vcsr-error` with what went wrong.

What the page uses of the module:

| Export | |
|---|---|
| `memory` | where the texts and the lists of a call are |
| `__indirect_function_table` | where the functions are that the module gives by number |
| `_initialize`, `_vinit`, `boot` | the start |
| the functions of the app with `@[export: 'name']` | for a script of the page: `boot(url)` returns the exports |

## What goes across

- **A node is a number.** `host_clone`, `host_slot_at`, `host_anchor_at` and
  `host_anchor_text` give one, for a node that the page keeps in a list. It stays there, with
  the tree it is in, until the module gives the number back (`host_free`, `host_free_all`),
  which a view does when it goes. The page uses the number again for another node, and a
  number that is given back twice is an error. `stats()` of `app.js` counts those in use.
- **A text is where it starts and its length**, in UTF-8, in the memory of the module. The
  page reads it during the call and keeps nothing of the memory. For a text that goes the
  other way, the page asks the module where to write it (`vcsr_input_ptr(length)`), and the
  module copies it from there.
- **A function is its place in the table** of the module. `host_init` gives the page the three
  that it calls back, before anything else, and `host_follow_links` two more.

A module cannot keep a node itself. WebAssembly has a type for something of the page
(`externref`), but not in its memory, where V has its structs and arrays: clang takes one as a
parameter or a variable of a function, and refuses it in a struct, an array or a global that is
written ([LLVM #141011](https://github.com/llvm/llvm-project/issues/141011)).

## A component on the page

This is all that a small module asked for, as
[`tests/phase_07_wasm_module_test.v`](../tests/phase_07_wasm_module_test.v) wrote it down. Its
template is

```html
<section>
  <h1>{{ name }}: {{ count }}</h1>
  <p>{{ count * 2 }}</p>
  <input @bind="name">
  <button @click="more">+</button>
</section>
```

and as the page starts:

```
host_init(fn, fn, fn)
host_register_template("<section><h1></h1><p></p><input><button>+</button></section>", "")
host_clone(1)
host_slot_at(2, [0])
host_slot_at(2, [1])
host_slot_at(2, [2])
host_slot_at(2, [3])
host_set_text(3, "you: 0")
host_set_text(4, "0")
host_typed(5)
host_set_value(5, "you", "", 1)
host_on_input(5, 0, 0)
host_on(6, "click", "", "", 1, 0)
host_mount(2, "#app")
```

The template goes over once, for the browser to parse, and each view is a clone of it. Then
the module asks for the nodes that change, by the way to them from the root, once. So a click
is no more than what it changed:

```
host_set_text(3, "you: 1")
host_set_text(4, "2")
```

and typing a name into the field no more than

```
host_set_text(3, "Ana: 1")
host_typed(5)
host_set_value(5, "Ana", "", 5)
```

A field is the one thing that the user changes too, and what they are typing must stay as they
typed it (`2.50`, half a date) while it says the same as the signal. So the module asks for the
text that is there (`host_typed`, -1 when nobody is typing in it), and says of the value that it
gives whether it is what that text says (the 4 in the 5; the 1 is that a `@bind` gives it). The
page writes it over the text only if it is not.

What comes and goes (`@if`, `@for`, a component) has its place marked with a comment, the
anchor. Its root is a clone too, put before the anchor (`host_insert_before`, which also moves
it) and taken out (`host_remove`).

## Events

`host_on` waits for an event on a node. With it go the modifiers and the keys of the template
(`.prevent`, `.enter`), which the page looks at first, and two numbers: which listener of the
module it is, and which use of that place, as the place of one that is gone is used again. The
page calls `vcsr_dispatch(id, generation)`, and the module leaves out one that is gone.

`host_on_input` is for `@bind`: what the field holds comes along
(`vcsr_dispatch_input(id, generation, text, length)`).

While a handler runs, `$event` asks for more if the handler uses it: `host_event_text` for the
name of the event, the value of its field or its key, and `host_event_flags` for the keys that
are held and whether a box is on.

## The address

For an app with routes. `host_address` writes the path and the query where the module says,
`host_visit` and `host_back` go to another, and `host_follow_links` has the page ask the
module, at each click on a link, whether it has a page for that path (`has_page`), and tell it
when the address is another (`moved`).

## What V's library asks for

V's library stands on a C library, which asks a system for things by the names of
[WASI](https://wasi.dev). `vcsr_host.js` has those that a page can give:

| | |
|---|---|
| `fd_write` | to 1 and 2: the console |
| `clock_time_get` | the time, and one that only goes forward |
| `random_get` | random bytes of the browser |
| `environ_sizes_get`, `fd_prestat_get` | that there are no variables, and no folder |
| `proc_exit` | an error: a page does not end |

All else (files, sockets, waiting) gets the answer that there is no such thing, which V has
as an error.

## What holds the two to it

- clang compiles the module with the header, so a call that is not as the header says is an
  error of the build.
- [`tests/phase_07_wasm_module_test.v`](../tests/phase_07_wasm_module_test.v) runs a module
  that V and clang made, in Node, with a page that only writes down what it is asked for (as
  above), and compares each function of the header with that of the JS.
- `make examples` runs the examples, and the edge cases of `testdata/`, in Chrome.

## From V to wasm

`vcsr build` has V write C (`v -gc none -o core.c`), and the clang of a
[wasi-sdk](https://github.com/WebAssembly/wasi-sdk) compile that. [toolchain/wasm.v](../toolchain/wasm.v)
has each flag, with why it is there, and [runtime/wasi_compat](../runtime/wasi_compat/README.md)
the few headers that V's C asks for and a WASI system has not.

V has a backend of its own for wasm (`v -b wasm`), which needs no C compiler. It does not
compile vcsr's runtime: in June 2026 (V `c0624b2`) it took numbers, structs, fixed arrays and
text, and refused dynamic arrays, maps, interfaces, sum types, generics and closures. What it
would need is in a [proposal](proposals/V-WASM-BROWSER.md).

What to know of the way through C:

- **A module that is valid may still not run.** `wasm-validate` passed for programs whose
  closures and maps then failed. So the tests of vcsr run what they compile.
- **`_vinit` has to be called.** A module of this kind has no `main` that does it, so without
  the call the constants and globals of V are empty.
- **No garbage collector** (`-gc none`): V's looks for pointers on the stack of the machine,
  and a module can't see its own.
- **C is at hand.** V can call what clang compiles with it, so what V has no word for, like
  SIMD, can be a function in C (`fn C.sum(…)`).

### Closures

V makes a function that captures (`fn [x] () { … }`) with machine code that it writes as it
runs, which WebAssembly does not have. With V 0.5.3 such a program compiles, and the call
traps, so vcsr refuses to build it. A newer V (as of `b990658`, December 2026) has a pool of
functions instead, 256 for each type, written when it compiles. They run in Chrome, but with no
garbage collector nothing gives one back.

So vcsr has none: an effect, a handler or a prop is a function at the top level and a pointer
to what it works on, as in the names that end in `_ctx`.

### Low addresses

V's `vmemcpy`, `vmemmove`, `vmemset` and `vmemcmp` take an address up to `0xFFFF` for null, and
do nothing. A module has its stack there, if clang puts it: then arrays that are written out
come out empty, and a map with text keys finds nothing. vcsr has a larger stack, first in the
memory, so that what is used of it is above that.

## What is not there: the rest of the browser

A component can't call `fetch`, `localStorage`, a timer, the clipboard or anything else that
the page has and [STATUS.md](STATUS.md#apps) does not list. None of it is in WebAssembly: each
is a function that the page has to give the module. Two things are missing:

1. **A way out:** functions of `vcsr_host.js` that the V of an app can call. The nodes and the
   events go that way already.
2. **A way back:** what answers later calls the module when it does. An event does that: the
   module gives the page a number for each listener, and the page calls with it. A `fetch` can
   do the same. (A module that waits in the middle of a call, as JSPI has it, was in Chrome
   alone in June 2026.)

[examples/webapi-demo](examples/webapi-demo) shows that both work, with a module written by
hand and a page of its own: it uses `localStorage`, and `fetch` calls it back.

Until then, a script of the page can do it. A function of the app with `@[export: 'name']` is
one that the page can call, on the object that `boot(url)` gives: `vcsr wasm` compiles a module
for a page of your own ([the commands](../cmd/vcsr/README.md)).
