module main

import vcsr { Signal }

// Ask is a dialog, a view of its own beside the page. As it closes it takes back what is
// wrong, which it still shows then.
@[vcsr.Component]
struct Ask {
	errors &Signal[[]string]
}

fn (mut a Ask) on_destroy() {
	a.errors.set([])
}
