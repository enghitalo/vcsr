// Forms — the edge cases of events and form fields in one component. The native test
// (forms_test.v) and the Chrome check (../check.mjs) do the steps of ../steps.txt on the
// page and compare what it shows after each with ../renders.txt, so the mock DOM and the
// browser must agree.
module main

import vcsr { DomEvent, Signal, signal }

enum Size {
	small
	medium
	large
}

struct Line {
	id   int
	text &Signal[string] = signal('')
	qty  &Signal[int]    = signal(1)
	done bool
}

@[vcsr.Component]
struct Forms {
	sizes  []Size   = [.small, .medium, .large]
	colors []string = ['green', 'blue']
mut:
	name   &Signal[string] = signal('Ana')
	age    &Signal[int]    = signal(30)
	price  &Signal[f64]    = signal(1.5)
	agree  &Signal[bool]   = signal(false)
	size   &Signal[Size]   = signal(Size.medium)
	color  &Signal[string] = signal('green')
	first  &Signal[string] = signal('red')
	second &Signal[string] = signal('pink')
	count  &Signal[int]    = signal(2)
	notes  &Signal[string] = signal('two\nlines')
	max    &Signal[int]    = signal(500)
	level  &Signal[int]    = signal(400)
	code   &Signal[string] = signal('AB')
	unit   &Signal[string] = signal('kg')
	busy   &Signal[bool]   = signal(false)
	open   &Signal[bool]   = signal(true)
	brief  &Signal[bool]   = signal(false)
	lines  &Signal[[]Line] = signal([Line{
		id: 1
	}, Line{
		id:   2
		done: true
	}])
	log    &Signal[string] = signal('')
}

fn (mut f Forms) say(s string) {
	f.log.set((f.log.get() + ' ' + s).trim_space())
}

fn (mut f Forms) reset() {
	f.name.set('')
	f.age.set(0)
	f.price.set(0.25)
	f.agree.set(true)
	f.size.set(.large)
	f.color.set('purple') // no option has it
	f.count.set(3)
	f.notes.set('')
	f.level.set(50)
}

// rename changes what the first options of `color` stand for, and back
fn (mut f Forms) rename() {
	first := f.first.get()
	f.first.set(if first == 'red' { 'rose' } else { 'red' })
	f.second.set(if first == 'red' { 'red' } else { 'pink' })
}

// set_code takes only capitals: the field shows what the signal holds, not what was typed
fn (mut f Forms) set_code(v string) {
	f.code.set(v.to_upper())
}

// set_unit refuses `none`: the field goes back to what it showed
fn (mut f Forms) set_unit(v string) {
	f.unit.set(if v == 'none' { f.unit.get() } else { v })
}

// refused leaves the state as it is: the checkbox goes back too
fn (mut f Forms) refused() {
	f.busy.set(f.busy.get())
}

fn (mut f Forms) pressed(e DomEvent) {
	mut held := ''
	for key, down in {
		'ctrl':  e.ctrl
		'shift': e.shift
		'alt':   e.alt
		'meta':  e.meta
	} {
		if down {
			held += key + '+'
		}
	}
	f.say('${e.name}:${held}${e.key}:${e.value}')
}

fn (mut f Forms) toggle(id int, on bool) {
	mut lines := f.lines.get().clone()
	for i, line in lines {
		if line.id == id {
			lines[i] = Line{
				...line
				done: on
			}
		}
	}
	f.lines.set(lines)
}
