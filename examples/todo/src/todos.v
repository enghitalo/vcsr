// Todos — LOGIC only; the template is todos.html and its styles todos.css.
module main

import vcsr { Signal, signal }

struct Todo {
	id    int
	text  string
	steps []string
mut:
	done bool
}

@[vcsr.Component]
struct Todos {
	tabs []string = ['all', 'open', 'done']
mut:
	items &Signal[[]Todo] = signal([
		Todo{
			id:    1
			text:  'Water the plants'
			steps: ['Fill the can', 'Skip the cactus']
		},
		Todo{
			id:   2
			text: 'Book the dentist'
			done: true
		},
		Todo{
			id:    3
			text:  'Bake bread'
			steps: ['Feed the starter', 'Knead', 'Wait']
		},
	])
	tab   &Signal[string] = signal('all')
	draft &Signal[string] = signal('')
	last  int             = 3 // the id of the newest todo
}

// shown is the list the page renders: the template loops over it as over a field.
fn (mut t Todos) shown() []Todo {
	tab := t.tab.get()
	return t.items.get().filter(tab == 'all' || it.done == (tab == 'done'))
}

fn (mut t Todos) left() int {
	return t.items.get().filter(!it.done).len
}

fn (mut t Todos) add() {
	text := t.draft.get().trim_space()
	if text == '' {
		return
	}
	t.last++
	mut items := t.items.get().clone()
	items << Todo{
		id:   t.last
		text: text
	}
	t.items.set(items)
	t.draft.set('')
}

fn (mut t Todos) toggle(id int) {
	mut items := t.items.get().clone()
	for mut todo in items {
		if todo.id == id {
			todo.done = !todo.done
		}
	}
	t.items.set(items)
}

fn (mut t Todos) remove(id int) {
	t.items.set(t.items.get().filter(it.id != id))
}

fn (mut t Todos) sort() {
	t.items.set(t.items.get().sorted(a.text < b.text))
}
