// Recipe — the page of /recipes/:id. It stays while the user goes from one recipe to the next:
// `id` is another one, and what shows it follows. For how many it is stays as well.
module main

import vcsr { Prop, Signal, signal }

@[vcsr.Component]
struct Recipe {
	id     Prop[string]
	people &Signal[int]      = signal(2)
	kept   &Signal[[]string] = kept
}

// dish is the one that the address names, or one with no name.
fn (r &Recipe) dish() Dish {
	return dishes[r.at()] or { Dish{} }
}

fn (r &Recipe) at() int {
	id := r.id.get()
	for i, dish in dishes {
		if dish.id == id {
			return i
		}
	}
	return -1
}

fn (r &Recipe) before() Dish {
	return dishes[(r.at() + dishes.len - 1) % dishes.len]
}

fn (r &Recipe) after() Dish {
	return dishes[(r.at() + 1) % dishes.len]
}

fn (r &Recipe) is_kept() bool {
	return r.id.get() in r.kept.get()
}

fn (r &Recipe) keep() {
	id := r.id.get()
	r.kept.set(if r.is_kept() {
		r.kept.get().filter(it != id)
	} else {
		[...r.kept.get(), id]
	})
}
