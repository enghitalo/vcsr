# testdata/typing-edges

What a field shows while someone is typing in it, or clicking it (roadmap 6). A signal
follows each key and its bindings run again each time, so one that writes what the signal
holds at the wrong moment changes the number that is being typed, moves the text cursor or
undoes the click. Here the same number is in every kind of field, in signals of each type;
the same choice in options and radio buttons that write it in another way; and boxes are in
rows that a click writes again.

[`steps.txt`](steps.txt) is what a user does, one action per line (`type` is a key at a
time), and line *n* + 1 of [`renders.txt`](renders.txt) is what the page shows after *n* of
them: its markup, then what each field holds. `src/typing_test.v` does the steps on the mock
DOM (`make test`; with `RENDERS=1` it writes `renders.txt` anew: read its diff), and
[`check.mjs`](check.mjs) does them in Chrome (`make examples`), then checks what only a
browser has: dates changed a part at a time, the text cursor, and the arrows of a number.

It is a test fixture, not an example: `make screenshots` skips it.
