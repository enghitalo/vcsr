# Example: conditional

An inbox whose blocks come and go: an `@if` / `@else-if` / `@else` chain, an
`@if` with no `@else`, and a chain nested inside a block, next to a two-way
input.

![An inbox with "2 new messages.", an open draft showing its subject, and "Sent: 1"](screenshot.png)

## Run it

```sh
vcsr wasm examples/conditional/src
vcsr serve examples/conditional/wasm     # open http://localhost:3000
```

**Receive** moves the status through its three branches and **Write** opens the
draft. `make screenshots` re-runs [check.mjs](check.mjs) in Chrome and refreshes
the image above.

## How a block renders

From [src/inbox.html](src/inbox.html):

```html
<p @if="unread == 0" class="status empty">No new mail.</p>
<p @else-if="unread == 1" class="status one">One new message.</p>
<p @else class="status many">{{ unread }} new messages.</p>
```

- Only the branch that holds is in the DOM. The chain leaves one empty comment
  (`<!---->`) in the page, and the branch is placed right before it.
- Each branch is a template of its own, cloned when its condition starts to hold.
  While the same branch holds, a write patches its bindings and leaves its
  elements alone.
- A branch that stops holding is removed, and its effects, DOM listeners and node
  handles are given back. What must outlive it belongs in a signal: the subject is
  still there when the draft opens again.
- A condition runs before the bindings of the block it guards, so
  `<b @if="items.len > 0">{{ items[0] }}</b>` never reads an empty list.

| Rule | Why |
|---|---|
| `@else` / `@else-if` directly follows an `@if` or `@else-if` sibling; whitespace and comments may sit between them | anything else is a build error |
| the root element of a template takes no `@if` | a view needs one root: wrap it |
| `@if` and `@for` don't go on the same element | put the condition on a wrapper, or filter the list |

A child component as a branch leaves only the anchor until child components
render ([roadmap](../../docs/ROADMAP.md) item 7).

## Files

- the triplet `inbox.{v,html,css}`
- a browser entry that mounts the view into `#app`, and a native entry
- the native test [src/inbox_test.v](src/inbox_test.v) (`make test`)
- the browser check [check.mjs](check.mjs) (`make examples`)
