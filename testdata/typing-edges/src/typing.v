// Typing — what a field shows while someone is at it: typing a number, a key at a time, or
// clicking a box. A binding that wrote what the signal holds at the wrong moment would
// change the number, or undo the click. The native test (typing_test.v) and the Chrome check
// (../check.mjs) do the steps of ../steps.txt on the page and compare what it shows after
// each with ../renders.txt.
module main

import vcsr { Signal, signal }

// Place has a text of its own for each value, which is not its name.
enum Place {
	inside
	terrace
}

fn (p Place) str() string {
	return if p == .inside { 'Inside' } else { 'On the terrace' }
}

struct Task {
	id     int
	seen   int
	urgent bool
	done   &Signal[bool]   = signal(false)
	level  &Signal[string] = signal('')
}

struct Moment {
	kind string
	at   &Signal[string]
}

@[vcsr.Component]
struct Typing {
	places  []Place  = [.inside, .terrace]
	moments []Moment = [Moment{'date', signal('2026-01-15')}, Moment{'month', signal('2026-01')},
		Moment{'week', signal('2026-W03')}, Moment{'time', signal('10:15')},
		Moment{'datetime-local', signal('2026-01-15T10:15')}]
mut:
	count  &Signal[int]    = signal(30)
	most   &Signal[int]    = signal(100) // what the range goes to
	small  &Signal[u8]     = signal(u8(7))
	price  &Signal[f64]    = signal(1.5)
	ratio  &Signal[f32]    = signal(f32(0.5))
	big    &Signal[f64]    = signal(1500000.0)
	rate   &Signal[f64]    = signal(1.5)
	guests &Signal[int]    = signal(0)
	place  &Signal[Place]  = signal(Place.inside)
	yes    &Signal[bool]   = signal(false)
	no_day &Signal[string] = signal('2026-01-15')
	flag   &Signal[Flag]   = signal(Flag(false))
	word   &Signal[string] = signal('abc')
	code   &Signal[string] = signal('AB')
	tasks  &Signal[[]Task] = signal([Task{
		id: 1
	}, Task{
		id: 2
	}])
	log    &Signal[string] = signal('')
}

fn (mut t Typing) say(s string) {
	t.log.set((t.log.get() + ' ' + s).trim_space())
}

// halve takes a number and keeps half of it: the field never holds what was typed
fn (mut t Typing) halve(v string) {
	t.count.set(v.int() / 2)
}

// opened writes the list again, as marking an item as seen does
fn (mut t Typing) opened(id int) {
	mut tasks := t.tasks.get().clone()
	for i, task in tasks {
		if task.id == id {
			tasks[i] = Task{
				...task
				seen: task.seen + 1
			}
		}
	}
	t.tasks.set(tasks)
}

fn (mut t Typing) set_urgent(id int, on bool) {
	mut tasks := t.tasks.get().clone()
	for i, task in tasks {
		if task.id == id {
			tasks[i] = Task{
				...task
				urgent: on
			}
		}
	}
	t.tasks.set(tasks)
}

// only_clear takes no other day than none
fn (mut t Typing) only_clear(day string) {
	if day == '' {
		t.no_day.set('')
	}
}

// refuse leaves the state as it is, and says so to what follows it
fn (mut t Typing) refuse() {
	t.yes.set(t.yes.get())
}
