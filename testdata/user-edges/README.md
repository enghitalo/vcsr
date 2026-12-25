# testdata/user-edges

What the browser does by itself when a user clicks, types or presses a key (roadmap 6):
what each kind of field starts with and makes of the text it is given, which of a group of
radio buttons goes off, who hears of a click, what Enter does in a form, and which field
stops it from being sent.

A native test uses the page as a user does (`View.click`, `input`, `check`, `press`), so
the mock DOM has to do all of that too. This page is how the two are kept alike:
[`steps.txt`](steps.txt) is what the user does, one action per line, and line *n* + 1 of
[`renders.txt`](renders.txt) is what the page shows after *n* of them, its markup and then
what each field holds. `src/user_test.v` does the steps on the mock (`make test`; with
`RENDERS=1` it writes `renders.txt` anew: read its diff), and [`check.mjs`](check.mjs) with
mouse and keyboard in Chrome (`make examples`).

[`testdata/control-edges`](../control-edges) goes on with buttons, labels and the Tab key,
and [`testdata/form-edges`](../form-edges) does the same for what vcsr adds: bindings,
events and their modifiers. None is an example: `make screenshots` skips them.
