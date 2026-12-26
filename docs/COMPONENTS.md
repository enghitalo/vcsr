# Components

How components are declared, used, put together and compiled in vcsr, and what that costs.
Read alongside [ARCHITECTURE.md](ARCHITECTURE.md) (the file triplet, and the plain V it
becomes) and [DESIGN.md](DESIGN.md) (the clone-and-patch render model).

> Status: what is here works, natively and in the browser.
> [examples/components](../examples/components) shows it, and
> [testdata/component-edges](../testdata/component-edges) has the edge cases. What is not
> there yet is in [§8](#8-not-there-yet).

## 1. A component is a file triplet

A component is a `@[vcsr.Component]` struct plus its co-located template and styles,
sharing a basename:

```
counter/
├── counter.v      # logic: the struct, signal fields, handlers, lifecycle hooks
├── counter.html   # template (vcsr dialect)
└── counter.css    # scoped styles (optional)
```

`counter.v` holds **only logic**: vcsr generates `view()`/`style()` into
`counter.gen.v`. See [ARCHITECTURE.md](ARCHITECTURE.md).

## 2. Referencing a component: PascalCase = the struct name

A component is used in a template by a **PascalCase tag equal to its struct
name**, a 1:1 mapping with no prefix or kebab-case transform to remember:

```html
<!-- home.html -->
<main>
  <Button label="+1" @pressed="inc" />
  <UserCard :user="current" />
</main>
```

`<Button>` is `struct Button`, `<UserCard>` is `struct UserCard`. The components of a
directory can use each other: `vcsr gen src` (and `vcsr wasm src`) reads every triplet in
it, then generates each one knowing the others.

The parser tells a component from an element by the **leading-uppercase rule**
(`parser.is_component_name`): `<Button>` is a component, `<button>` an element. A name that
is all HTML in capitals too, like `<H1>` or `<A>`, stays HTML, so a component cannot be
called that, and vcsr says so.

### The invariant that makes PascalCase safe

HTML is case-insensitive: a browser's HTML parser lowercases tag names, so
`<Button>` would become `<button>` (a real element, a silent collision). vcsr
avoids this by a hard rule:

> **A component tag is resolved at compile time and never appears in the static
> skeleton handed to the browser's `<template>` parser.**

What the skeleton has there is an anchor, a `<!---->`, and the view of the component goes
before it. Because the browser never sees `<Button>`, the case-folding footgun cannot fire.

## 3. Props and events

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

## 4. Composition: each component is a view of its own

A component keeps its own `<template>`, registered once, and its own generated `view()`.
Making the view of whoever uses it makes the component too, and puts it before its anchor.

- Its markup and its code are in the wasm once, however many use it.
- It works the same anywhere: in an element, as the branch of an `@if`, as the row of a
  `@for`, as all there is to the template of another component.
- It may use itself under an `@if` or a `@for`, as a tree does; without one it would never
  end, and vcsr says so. There is room for 700 to 1,500 levels or so, as the component is. One
  that goes deeper stops the page with an error (with V 0.5.3, the last few before that may show a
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

The first design of vcsr had the template of a component that is used once merged into that
of its parent, to save a clone. This is what there is to save, measured in Chrome on what
`vcsr wasm` builds: a `<span>` with a text, an attribute and a listener, written out in the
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

## 5. Cost model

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

## 6. Lifecycle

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
  for one, is yours to dispose (`vcsr.effect_handle_ctx`).
- A row that moves in its list does not leave it, so it runs neither.
- A component that is built and thrown away before it got on the page runs neither.
- What `on_mount()` writes shows at once: `examples/components` starts the draft of a title
  there.

The page has to be mounted: `runtime.mount_view(view, '#app')`. A native test that only
looks at `view()` runs no hooks.

## 7. What the generated code looks like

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

It is **plain V that imports only the `vcsr` runtime**, and the modules of the types it
names: no `$`-builtins, no V compiler changes (the cardinal rule,
[ARCHITECTURE.md](ARCHITECTURE.md)). Functions with a context, not closures: V 0.5.3 has
none on wasm, and a newer V has few.

## 8. Not there yet

- **Content** (`<Card>…</Card>`): how whoever uses a component gives it markup. It will be
  a `<slot/>` in the template of the component; until then vcsr refuses it.
- **Dynamic components** (`<component :is="expr">`): a chain of `@if` does it when there are
  a few to choose from.
- **`@bind` and `class:name` on a component:** give it the signal (`:value="email"`), or a
  prop that says how it should look.
- **Components of other directories:** a template uses those beside it.
- **Waiting for something in a hook** (a timer, a `fetch`): V on wasm has no way to be
  called back by the browser yet, see [WEB-API-SUPPORT.md](WEB-API-SUPPORT.md).
