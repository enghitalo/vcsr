module main

import vcsr as ui

// Count writes a signal of whoever uses it.
@[ui.Component]
struct Count {
	n    &ui.Signal[int]
	step int = 1
}
