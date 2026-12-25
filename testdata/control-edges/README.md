# testdata/control-edges

What buttons, labels, forms and fields do by themselves when a user gets to them with the
mouse or with a key (roadmap 6): what a press of the mouse fires and in which order, who
hears of a click on something that is disabled, when the space bar clicks, what a label is
for, what a reset puts back, what a field takes, and where the Tab key goes.

Together with [`testdata/user-edges`](../user-edges), this page keeps the mock DOM's user
(`View.click`, `press`, `input`) like a real one: `src/controls_test.v` does the steps of
[`steps.txt`](steps.txt) on the mock (`make test`; with `RENDERS=1` it writes
[`renders.txt`](renders.txt) anew: read its diff), and [`check.mjs`](check.mjs) does them
with mouse and keyboard in Chrome (`make examples`). Both must show the same page after
each.

It is a test fixture, not an example: `make screenshots` skips it.
