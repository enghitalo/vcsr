# Example: forms

A table to book: a field of each kind bound to a signal of its own type, and events that
say what the user did.

![A booking form filled in: name, five guests, 21:00, a deposit of 7.50 per guest, a voucher, the terrace chosen and a request typed; the deposit adds up to 33.75. Below, a booking already made, with a Cancel button](screenshot.png)

## Run it

```sh
vcsr build examples/forms
vcsr serve examples/forms     # open http://localhost:3000
```

Type a name and press Enter to book; Esc starts over. `make screenshots` re-runs
[check.mjs](check.mjs) in Chrome and refreshes the image above.

## Fields

From [src/booking.html](src/booking.html), with the signals of
[src/booking.v](src/booking.v):

```html
<input @bind="name">                              <!-- Signal[string] -->
<input type="number" @bind="guests">              <!-- Signal[int] -->
<input type="number" step="0.5" @bind="deposit">  <!-- Signal[f64] -->
<input type="checkbox" @bind="asks">              <!-- Signal[bool] -->
<select @bind="time">                             <!-- Signal[string] -->
  <option @for="t in times" :disabled="t in full">{{ t }}</option>
</select>
<label @for="p in places">                        <!-- Signal[Place], an enum -->
  <input type="radio" name="place" :value="p" @bind="place"> {{ p }}
</label>
```

`@bind` shows what the signal holds and writes what the user changes, in the signal's
type: there is nothing to parse in the handlers, and `guests * deposit` is a sum.

| Field | What the signal gets |
|---|---|
| text, `<textarea>`, a date, a color, … | its text |
| `type="number"`, `type="range"` | the number; 0 while there is none (nothing typed yet, or only `-`) |
| `type="checkbox"` | whether it is on: a `bool` |
| `type="radio"` | the `value` of the one that is on; those with the same signal follow |
| `<select>` | the `value` of the option, or its text if it has none |

- While someone types, their text stays as it is (`1.`, `2.50`, half a date) and the signal
  has what it says so far. When they are done, a text that says something else than the
  signal, like `2.5` in an `int`, is replaced by what the signal holds.
- A number that is too big or too small for the type becomes the nearest one it can hold.
- A `<select>` or a radio button whose options come from a `@for` shows the signal's
  value as soon as an option has it.
- For an enum, the value is the text that V writes for it (its `str()`) or its name
  (`terrace`). A text that is neither changes nothing.
- One way only: `:value="voucher"` shows, and `@input` decides what to write.
- `<button type="reset">` empties the fields, and the browser tells nobody. To put the
  signals back, let a method do it: `<form @reset.prevent="clear">`.

## Events

```html
<form @submit.prevent="book" @keydown.esc="clear">
<input :value="voucher" @input="voucher.set($event.value.to_upper())">
```

What comes after the name changes when the handler runs, or what the browser does:

| | |
|---|---|
| `.enter`, `.esc`, `.tab`, `.space`, `.up`, `.f1`, `.a`, … | on a key event, only for that key (or one of them, if there are several) |
| `.ctrl`, `.shift`, `.alt`, `.meta` | on a key or mouse event, only with that key held |
| `.self` | not for an event that fired on an element inside this one |
| `.prevent` | the browser does not do its own: send the form, follow the link, type the key |
| `.stop` | the elements around this one do not get it |
| `.once` | only the first time |

They work together: `@keydown.enter.prevent` keeps Enter from the browser and leaves the
other keys alone.

`$event` in a handler is a `vcsr.DomEvent`: `value` and `checked` of the field it fired on,
`key`, and `ctrl`, `shift`, `alt` and `meta`. Pass a part of it, or all of it to a method
that takes one.

## Attributes that are there or not

`:disabled="!ready"` adds `disabled` while the expression is `true` and takes it away
when it is not. The same goes for `checked`, `required`, `readonly`, `hidden`, `open` and
HTML's other boolean attributes. Any other shows its value: `:aria-expanded="open"` is
`"true"` or `"false"`, as it should be.

## Files

- the triplet `booking.{v,html,css}`
- [index.html](index.html), the page around it, with the styles of the whole page
- the native test [src/booking_test.v](src/booking_test.v) (`make test`), which types,
  chooses and presses keys on the mock DOM
- the browser check [check.mjs](check.mjs) (`make examples`)
