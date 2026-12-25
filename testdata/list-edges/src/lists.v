// Lists — the edge cases of @for in one component. The native test (lists_test.v) and
// the Chrome check (../check.mjs) both type the commands of ../steps.txt into the page
// and compare what it shows after each with ../renders.txt, so the mock DOM and the
// browser must agree.
module main

import store
import vcsr as ui { Signal, signal }

struct Task {
	id   int
	name string
	subs []string
	done bool
}

@[ui.Component]
struct Lists {
	days  [3]string          = ['mon', 'tue', 'wed']! // a fixed array
	sizes []Size             = [.big, .small]
	names Names              = ['x', 'y'] // an alias
	cells []Cell             = [Cell(7), 'seven']
	grid  [][]f64            = [[1.5, 2.0], [0.25]]
	keys  &Signal[[]Key]     = signal([Key{8}])
	rows  &Signal[[]ListRow] = signal([ListRow{9}])
mut:
	tasks &Signal[[]Task] = signal([
		Task{1, 'one', ['a', 'b'], false},
		Task{2, 'two', [], true},
		Task{3, 'three', ['c'], false},
	])
	posts &Signal[[]store.Post] = posts()
	notes &Signal[[]Note]       = signal([note('n1'), note('n2')])
	tags  &Signal[[]string]     = signal(['t', 'u'])
	open  &Signal[bool]         = signal(true)
	n     &ui.Signal[int]       = ui.signal(2)
	pick  &Signal[string]       = signal('u')
	log   &Signal[string]       = signal('')
	cmd   &Signal[string]       = signal('')
	title string                = 'shop'
}

fn (mut l Lists) shown(done bool) []Task {
	return l.tasks.get().filter(it.done == done)
}

fn (mut l Lists) say(s string) {
	l.log.set(s)
}

// posts is what the field starts with. As the field's default itself, V 0.5.3 loses its
// type in lists_test.v, which does not import `store`, for some values of VJOBS
fn posts() &Signal[[]store.Post] {
	return signal(store.posts())
}

// run does what `cmd` says, e.g. `order 3 1` or `tags x y`
fn (mut l Lists) run() {
	words := l.cmd.get().fields()
	if words.len == 0 {
		return
	}
	args := words[1..]
	match words[0] {
		'order' { l.order(args.map(it.int())) }
		'tags' { l.tags.set(args) }
		'n' { l.n.set(args[0].int()) }
		'open' { l.open.set(!l.open.get()) }
		'posts' { l.posts.set(l.posts.get().reverse()) }
		else { l.log.set('unknown command') }
	}
}

// order puts the tasks in the order of `ids`; an id that has no task gets a new one
fn (mut l Lists) order(ids []int) {
	now := l.tasks.get()
	mut out := []Task{}
	for id in ids {
		out << now.filter(it.id == id)[0] or { Task{id, 'task ${id}', ['new'], false} }
	}
	l.tasks.set(out)
}
