# Example: components

A playlist made of components: each song is one, with a title to edit in place and stars
to rate it, and the page around them hears what the user does in there.

![A list called Road trip, 4 of 5 stars on average, sorted with the best first. The title "Harbor lights" is being edited; each song shows its artist, its stars and a button that removes it](screenshot.png)

## Run it

```sh
vcsr build examples/components
vcsr serve examples/components     # open http://localhost:3000
```

Rate a song: the average follows. Type in a title and press **Best first** before you leave
the field: the song moves with what you typed, and only then does the page know the name.
`make screenshots` re-runs [check.mjs](check.mjs) in Chrome and refreshes the image above.

## How a component is used

A tag that starts with a capital is the component of that name, from the same directory.
From [src/playlist.html](src/playlist.html):

```html
<Stars label="Average" :value="average" readonly />
<Search label="Find a song" :text="query" />
<Song @for="track in found" :key="track.id" :track="track" @rated="rate(track.id, $event)"
  @renamed="rename(track.id, $event)" @removed="remove(track.id)" />
```

What it takes are the fields of its struct, and the type of a field says how. From
[src/stars.v](src/stars.v), [src/search.v](src/search.v) and [src/song.v](src/song.v):

| Field | Given by | In the component |
|---|---|---|
| `max int = 5` | `max="10"`, or `:max="n"` if `n` never changes | the value, once |
| `value Prop[int]` | `:value="track.stars"`, any expression, or `value="3"` | follows it: `value` in the template, `value.get()` in V. It is there to read |
| `text &Signal[string]` | `:text="query"`, a signal of the one who uses it | the same signal: both read it and write it |
| `rated EmitterOf[int]` | `@rated="rate(track.id, $event)"` | `rated.emit(4)` runs that, with 4 as `$event` |
| `removed Emitter` | `@removed="remove(track.id)"` | `removed.emit()`, with no value |

- A signal without a default has to be given, and so does a field marked `@[required]`.
  The rest may be left out: the field keeps its default, and an event nobody hears is no
  error.
- What is given is checked when the code is generated, and an error says where in the
  template: a field the component does not have, an event given as a value, a word where a
  number goes, a plain field given something that can change.
- A signal that is not given is the component's own, like the draft of
  [Editable](src/editable.v): every use has one, and it goes with its row when a list
  moves.
- The styles of a component are for its own template. Search and Editable both have an
  `<input>`, and neither knows how the other looks.

## When it is on the page

`on_mount()` runs once the component is on the page, and `on_destroy()` when it is about to
leave it, by an `@if`, an `@for` or the page. Editable starts its draft in the first:

```v
fn (mut e Editable) on_mount() {
	e.draft.set(e.text.peek())
}
```

A component that leaves gives back its effects, its DOM listeners and its node handles, and
so do those in it.

[docs/COMPONENTS.md](../../docs/COMPONENTS.md) has the whole story.

## Files

- five triplets: `playlist` (the page), `song`, `stars`, `search` and `editable`
- [index.html](index.html), the page around them, with the styles of the whole page
- the native test [src/playlist_test.v](src/playlist_test.v) (`make test`)
- the browser check [check.mjs](check.mjs) (`make examples`)
