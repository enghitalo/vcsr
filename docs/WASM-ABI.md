# What the module and the page ask of each other

An app that `vcsr build` made is two files that work as one: `core.wasm`, which has the
components, V's runtime and vcsr's, and `app.js`, which has the page. The module can't touch
an element: it asks `app.js` to, by number. This is what they say to each other.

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

A module cannot keep a node itself: a reference to something of the page (`externref`) can't
be in the memory of a program that clang compiled, only pass through it
([why](WASM-PATHS-ANALYSIS.md#externref-on-clang-19--works-only-in-transit)).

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

## What is not there

One module has all of the app. Two or more that share a memory (one for each page, say) are
something that V does not do and that nobody has written for it: earlier versions of this
page described how it could be, and a `wasm/` module had the plan of it, with nothing that
loaded such a chunk. [DESIGN.md](DESIGN.md#4-one-module) has what is known of it.
