# Example: todo

Todos to add, check, remove, filter and sort: a list whose rows keep their elements
while it changes, with a list inside each row.

![Four todos sorted A–Z. "Bake bread" is open and shows its three steps; two are checked and struck through; tabs filter by all, open and done](screenshot.png)

## Run it

```sh
vcsr wasm examples/todo/src
vcsr serve examples/todo/wasm     # open http://localhost:3000
```

Open a todo that has steps, then **Sort A–Z**: it moves, and it is still open.
`make screenshots` re-runs [check.mjs](check.mjs) in Chrome and refreshes the image
above.

## How a list renders

From [src/todos.html](src/todos.html):

```html
<li @for="(i, todo) in shown" :key="todo.id" class="todo" class:done="todo.done">
  <button class="check" @click="toggle(todo.id)"><b @if="todo.done">✓</b></button>
  <details>
    <summary>{{ i + 1 }}. {{ todo.text }}</summary>
    <ol class="steps"><li @for="step in todo.steps">{{ step }}</li></ol>
  </details>
  …
</li>
```

- The rows come from any expression that gives an array: a signal, a field, a method
  (`shown`), or a range (`0..n`). Writing a signal it reads renders the list again.
- `todo in shown` names the item, and `(i, todo) in shown` its index too, in the
  order of V's own `for`. The names are there for the row and everything in it.
- `:key` says which row belongs to an item. When the list changes, a row whose key is
  still in it stays: it moves if it has to, with its elements, so an open
  `<details>`, the text typed in it and the focus go with their item. (The focus only
  where the browser has `moveBefore`, as Chrome does.) Its bindings show what the item
  is now.
- The other rows are removed, and give back their effects, DOM listeners and node
  handles. New keys get new rows. As few rows as possible move.
- Without a `:key`, a row belongs to a place: the second row shows whatever is
  second. That is enough for rows that hold nothing of their own, like the tabs.
- The list acts before the bindings of its rows, so a row never reads an item that
  is gone.

| Rule | Why |
|---|---|
| a key belongs to one item | items that share a key get a row each, but which of them keeps which row is up to their order |
| change an item by writing the list: `items.set(…)` | a signal notices a write, not a change inside the array it holds |
| the root element of a template takes no `@for` | a view needs one root: wrap it |
| an element takes one `@for`, and no `@if` beside it | put the other on a wrapper, or filter the list |
| a loop variable is not called `type`, `it`, `match`, … | it is a variable of the V code vcsr generates |

A child component as a row leaves nothing until child components render
([roadmap](../../docs/ROADMAP.md) item 7).

## Files

- the triplet `todos.{v,html,css}`
- a browser entry that mounts the view into `#app`, and a native entry
- the native test [src/todos_test.v](src/todos_test.v) (`make test`)
- the browser check [check.mjs](check.mjs) (`make examples`)
