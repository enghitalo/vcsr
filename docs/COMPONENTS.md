# Components and templates

The guide: how a component is written, what its template can say, and how components are put
together. Each part has an example to open: [counter](../examples/counter) is the smallest,
and [components](../examples/components) shows sections 3 to 7. What works, and where that is
checked, is in [STATUS.md](STATUS.md); how it all works, in [ARCHITECTURE.md](ARCHITECTURE.md).

## 1. A component is three files

They have the same name, and are in the `src/` of an app:

```
counter/src/
├── counter.v      # what it knows and does: a struct, its fields and methods
├── counter.html   # what it shows
└── counter.css    # how it looks (optional): plain CSS, for the elements of this template alone
```

```v
module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Counter {
mut:
	count &Signal[int] = signal(0)
}

fn (mut c Counter) inc() {
	c.count.set(c.count.get() + 1)
}

fn (c &Counter) doubled() int {
	return c.count.get() * 2
}
```

```html
<main class="counter">
  <h1>{{ count }}</h1>
  <p>double {{ doubled }}</p>
  <button @click="inc">+1</button>
</main>
```

A **signal** is a value that says when it changes. `get()` in a template, or in what a
template calls, makes that part of the page follow it, and `set()` runs all that does. A
method with no arguments, like `doubled`, is a value of the template too: there is nothing to
declare for one that is computed. A plain field is a value that does not change.

There is no `view()` to write: vcsr makes it, in `counter.gen.v`, which is V to read and to
debug but not to change.

`@[vcsr.Component]` says which struct of the file is the component. The V can use the rest of
the V in `src/`, in other files and in modules, and `counter_test.v` can test it with no
browser (see [examples/counter](../examples/counter/src/counter_test.v)).

## 2. What a template can say

| | |
|---|---|
| Text | `{{ expr }}`, any V expression, anywhere in a text |
| Attribute | `:href="url"`; one that is there or not takes a bool: `:disabled="!ready"` |
| Class | `class:done="item.done"`; `:class="…"` adds to a `class` that is written |
| Event | `@click="inc"`, `@click="rate(id, 5)"`, `@click="count.set(0)"`; `$event` is what happened (a `vcsr.DomEvent`) |
| Its modifiers | `@submit.prevent`, `.stop`, `.once`, `.self`; keys: `@keydown.enter`, `@click.ctrl` |
| Form field | `@bind="signal"`: both ways, in the type of the signal (string, number, bool, enum) |
| Condition | `@if="cond"`, then `@else-if="cond"` and `@else` on the elements after it |
| List | `@for="item in items"`, or `@for="(i, item) in items"`, with a `:key="item.id"` that tells the rows apart |
| Component | `<Stars label="Quality" :value="track.stars" @rated="rate(track.id, $event)" />` |
| Page of the address | `<Routes />`, by the routes in `app.json` (see [router](../examples/router)) |

Names are those of the component: `count` is its field, `inc` its method, and the item of a
list the variable of its `@for`. In a value a signal stands for what is in it: `count + 1`, and
not `count.get() + 1`, though that is right too. One that is in something else (`task.done`,
or the item of a list of signals) does not: there it is `task.done.get()`.

What is there of each, with an example of its own: [text](../examples/template-basics),
[classes and styles](../examples/styling), [conditions](../examples/conditional),
[lists](../examples/todo), [events and forms](../examples/forms).

A mistake is an error of the build, with the line of the template. vcsr says what it can tell
from the V file of the component: a name that is no field or method, a `@bind` to what is not
a signal, a condition that is not a bool, a handler that needs arguments. Where it cannot tell
a type (the struct is in another file, or the expression is a longer one), V does, when it
compiles the generated file.

Markup that a browser would move is an error too, because the page would not be that of the
template: a `<p>` ends where a `<div>` begins, and the rows of a table go in a `<tbody>`.

## 3. Using a component

The name of its struct is its tag:

```html
<!-- home.html -->
<main>
  <Button label="+1" @pressed="inc" />
  <UserCard :user="current" />
</main>
```

`<Button>` is `struct Button`, `<UserCard>` is `struct UserCard`. The components of a
folder can use each other.

A tag that starts with a capital is a component: `<Button>` is one, and `<button>` an element.
What is HTML in capitals too, like `<H1>` or `<A>`, stays HTML, so a component cannot be
called that, and vcsr says so. The browser never sees such a tag: a component is on the page
as its elements, with a comment (`<!---->`) after them.

## 4. Props and events

What a component takes are the fields of its struct, and the type of a field says how it
is given:

```v
import vcsr { Emitter, EmitterOf, Prop, Signal }

@[vcsr.Component]
struct Stars {
	max   int = 5        // <Stars max="10" />                     given once
	value Prop[int]      // <Stars :value="track.stars" />         follows the expression
	rated EmitterOf[int] // <Stars @rated="rate(track.id, $event)" />  tells who uses it
	reset Emitter        // <Stars @reset="rate(track.id, 0)" />       the same, with no value
mut:
	open  &Signal[bool]  // <Stars :open="shown" />                a signal that both write
}
```

| Field | In its own template | In its V | Who writes it |
|---|---|---|---|
| any plain type | `max` | `s.max` | nobody: it is given once |
| `vcsr.Prop[T]` | `value` | `s.value.get()` | whoever uses the component |
| `&vcsr.Signal[T]` | `open`, also in `@bind` | `s.open.get()`, `.set(…)` | both |
| `vcsr.Emitter`, `vcsr.EmitterOf[T]` | `@click="rated.emit(n)"` | `s.rated.emit(n)` | |

- The expressions are those of the one who **uses** the component: `track`, `rate` and
  `shown` are its fields, methods and loop variables, and `$event` is what `emit(…)` was
  given.
- Without the `:`, what is given is the text itself, for a string, a number that the type
  has room for, or a bool (`readonly` alone is `true`, as in HTML). It works for a `Prop`
  too.
- A `Prop` evaluates the expression when it is read, so whatever reads it runs again when
  a signal in there is written. There is no copy to keep up to date, and a value that
  nobody reads is never computed.
- A plain field takes an expression only if what it names never changes, like another
  plain field. For a signal, a prop, a method or a loop variable, the field has to be a
  `Prop`: a value that is silently out of date is an error instead.
- An item of a list may hold a signal of its own. A field `on Prop[&Signal[bool]]` follows
  which one it is, and `@bind="on.get()"` writes it.
- A signal without a default, and a field marked `@[required]`, have to be given. A signal
  with a default that is not given is the component's own state: each use has one.
- A field called like a keyword of V is `@type` in the struct, and `type` in a tag and in a
  template. `:key` belongs to the `@for`, so a field with that name cannot be given.

vcsr checks all of that when it generates the code, and says where in the template:

```
page: <Stars> has no `stars`, but max, value, @rated, @reset, open (component Page, line 3, col 3 of the template)
page: `max` of <Stars> is given once, and `n` can change: make it a vcsr.Prop[int], which follows it (component Page, line 3, col 3 of the template)
page: "many" is no int, which `value` of <Stars> takes. An expression goes in :value="…" (component Page, line 3, col 3 of the template)
page: `title` has type string, and `value` of <Stars> has type int (component Page, line 3, col 3 of the template)
```

It knows the types that the logic file names, and tells a text, a number and a bool from one
another, and a signal from a value. The rest is for V to say, of the generated file: a longer
expression, a struct given for another one, a handler that gives a method the wrong thing.

### What several components share

A signal that belongs to no component in particular is a constant, and each component that
shows it or writes it has it as a field:

```v
const cart = signal([]string{})

@[vcsr.Component]
struct Badge {
	cart &Signal[[]string] = cart // a template knows only what its own component has
}
```

It is the same signal everywhere: what one component writes, the others show, and those
between them have nothing to pass on. The recipes with a star in
[examples/router](../examples/router) are kept like this.

## 5. Each component is a view of its own

A component keeps its own `<template>`, registered once, and its own generated `view()`.
Making the view of whoever uses it makes the component too, and puts it before its anchor.

- Its markup and its code are in the wasm once, however many use it.
- It works the same anywhere: in an element, as the branch of an `@if`, as the row of a
  `@for`, as all there is to the template of another component.
- It may use itself under an `@if` or a `@for`, as a tree does; without one it would never
  end, and vcsr says so. The stack of the wasm has room for 700 levels or so. One that goes
  deeper stops the page with an error (with V 0.5.3, the last few before that may show a
  text wrong).
- A part of a picture can be a component: one whose root is an element of SVG (`<g>`,
  `<circle>`) or of MathML (`<mfrac>`) is made as such. `<a>`, `<title>`, `<style>` and
  `<script>` are in HTML too, so as a root they are HTML: put a `<g>` around them.
- What it holds has one owner, its view: effects, listeners, node handles and the
  components in it go away with it, and it goes away with the view around it.
- Its styles are for the elements of its own template (see
  [examples/styling](../examples/styling)). Those of whoever uses it do not reach in, not
  even its outer element: to place a component, wrap it.

### Why it is not merged into the parent

The template of a component that is used once could be merged into that of its parent, to save
a clone. This is what there is to save, measured in Chrome: a `<span>` with a text, an attribute and a listener, written out in the
parent and as a component.

| | written out | as a component | per component |
|---|---|---|---|
| make a list of 2,000 rows with one in each | 24 ms | 28 to 30 ms | 2 to 3 µs |
| its layout, which the browser does | 55 ms | 55 ms | |
| make a page with 30 of them | 0.3 ms | 0.45 ms | 3 to 5 µs |
| a write that the 30 follow | 0.1 ms | 0.1 ms | nothing |

Each component also takes 330 B more of the module's memory.

A page would need some 200 components that are used once to be ready a millisecond
earlier. The price would be their markup and code again in each place, and a second way to
do props, state, hooks and styles that has to act just like the first. So vcsr has one way.

## 6. What it costs

Creation cost is the number of crossings from wasm to the browser:

```
creation ≈ (#cloneNode)  +  (#slot-node navigations)  +  (#initial binds)
```

A component adds one clone, and one insertion before its anchor. The binds are the same
wherever the markup is: each instance has listeners and first values of its own.

Update cost is `O(changed slots)`, through any number of components: a prop is read by the
slot that shows it, and nothing in between runs. This is the difference to a virtual DOM,
which renders the components again and compares, and to writing `innerHTML`, which parses
again and loses the focus, the selection and what is typed.

## 7. Its life

| Hook | When |
|---|---|
| `fn (mut c Chart) on_mount()` | once it is on the page, with everything that changed along with it |
| `fn (mut c Chart) on_destroy()` | before it leaves the page: by an `@if`, an `@for`, or with the view around it |

- The components in a component are mounted before it, and leave after it.
- Its elements are still on the page in `on_destroy()`, but no longer follow its signals:
  what it writes shows in the rest of the page, once it has left.
  Its props, and those of the components around it that leave with it, have the value from
  before the change that takes it away: the expression may be about something that is gone,
  like the `items[0]` of a list that is empty now. For that, a handler has to write a new
  list or map, and not one that it changed in place, which is the one from before too:
  `mut names := p.names.get().clone()`, then `names.delete('kay')` and `p.names.set(names)`.
- An effect that `on_mount()` makes (`vcsr.effect_ctx`) goes away with the component, and
  like the page itself runs after the `@if` around it. One made anywhere else, in a handler
  for one, is yours to dispose (`vcsr.effect_ctx` returns it).
- A row that moves in its list does not leave it, so it runs neither.
- A component that is built and thrown away before it got on the page runs neither.
- What `on_mount()` writes shows at once: `examples/components` starts the draft of a title
  there.

The page has to be mounted: `runtime.mount_view(view, '#app')`. A native test that only
looks at `view()` runs no hooks.

## 8. What vcsr makes of it

From [examples/components](../examples/components), for this row of the page:

```html
<Song @for="track in found" :key="track.id" :track="track" @rated="rate(track.id, $event)" … />
```

vcsr writes a function for each expression and each handler, and one that makes the
component with them:

```v
// playlist.gen.v (shortened)
fn playlist_r3_prop_track(ctxp voidptr) Track {
	mut row := unsafe { &runtime.ForRow[Track](ctxp) }
	mut track := row.item.get()
	return track
}

fn playlist_r3_on_rated(ctxp voidptr, event int) {
	mut row := unsafe { &runtime.ForRow[Track](ctxp) }
	mut p := unsafe { &Playlist(row.ctx) }
	mut track := row.item.get()
	p.rate(track.id, event)
}

fn playlist_r3_view(ctxp voidptr) runtime.View {
	mut child := &Song{
		track: vcsr.prop_ctx[Track](ctxp, playlist_r3_prop_track)
		rated: vcsr.emitter_of_ctx[int](ctxp, playlist_r3_on_rated)
	}
	return child.view()
}
```

It is plain V, that imports the runtime of vcsr and the modules of the types that it names.
These are functions with a pointer to what they work on, and not closures, as those are
[not for a page](WASM.md#closures).

## 9. Not there yet

- **Content** (`<Card>…</Card>`): how whoever uses a component gives it markup. It will be
  a `<slot/>` in the template of the component; until then vcsr refuses it.
- **Dynamic components** (`<component :is="expr">`): a chain of `@if` does it when there are
  a few to choose from.
- **`@bind` and `class:name` on a component:** give it the signal (`:value="email"`), or a
  prop that says how it should look.
- **Components of other directories:** a template uses those beside it.
- **Waiting for something in a hook** (a timer, a `fetch`): V on wasm has no way to be
  called back by the browser yet ([what that needs](WASM.md#what-is-not-there-the-rest-of-the-browser)).
