// The page of the edge cases of child components: ../steps.txt says what a user does on
// it, and ../renders.txt what it shows then, on the native mock and in Chrome.
module main

import vcsr { Signal, signal }
import vcsr.runtime
import store { Size, Track }

struct Own {
	n &Signal[int] = signal(10)
}

struct Note {
	done &Signal[bool]     = signal(false)
	tags &Signal[[]string] = signal([]string{})
}

struct Group {
	name   string
	tracks []Track
	@type  string
}

@[vcsr.Component]
struct Page {
	own     Own
	by      int               = 3
	choices &Signal[[]string] = signal(['tea', 'milk'])
	tree    &Signal[Leaf]     = signal(Leaf{'a', [Leaf{'b', [Leaf{'c', []}]}, Leaf{'d', []}]})
mut:
	title  &Signal[string]   = signal('one')
	large  &Signal[bool]     = signal(false)
	n      &Signal[int]      = signal(1)
	tracks &Signal[[]Track]  = signal([Track{1, 'Lull', ['calm', 'new']}, Track{2, 'Riot', ['loud']}])
	grid   &Signal[[][]int]  = signal([[1, 2], [3, 4]])
	choice &Signal[string]   = signal('milk')
	alive  &Signal[bool]     = signal(true)
	kids   &Signal[[]string] = signal(['x', 'y'])
	notes  &Signal[[]Note]   = signal([Note{}, Note{}])
	said   &Signal[string]   = signal('')
	names  &Signal[Names]    = signal(Names(['ann', 'bob']))
	errors &Signal[[]string] = signal([]string{})
	asked  runtime.View
}

fn (mut p Page) size() Size {
	return if p.large.get() { Size.large } else { Size.small }
}

fn (mut p Page) on_mount() {
	p.tell('+page')
}

fn (mut p Page) tell(what string) {
	p.said.set(p.said.get() + ' ' + what)
}

fn (mut p Page) drop(id int) {
	p.tracks.set(p.tracks.get().filter(it.id != id))
}

fn (mut p Page) rename(id int, title string) {
	mut tracks := p.tracks.get().clone()
	for i, t in tracks {
		if t.id == id {
			tracks[i] = Track{
				...t
				title: title
			}
		}
	}
	p.tracks.set(tracks)
}

fn (mut p Page) add() {
	id := p.tracks.get().len + 1
	mut tracks := p.tracks.get().clone()
	tracks << Track{id, 'Track ${id}', []string{}}
	p.tracks.set(tracks)
}

fn (mut p Page) turn() {
	p.tracks.set(p.tracks.get().reverse())
	p.notes.set(p.notes.get().reverse())
}

fn (mut p Page) groups() []Group {
	all := p.tracks.get()
	return [Group{'short', all.filter(it.title.len < 5), 'few'},
		Group{'long', all.filter(it.title.len >= 5), 'many'}]
}

fn (mut p Page) grow() {
	p.tree.set(Leaf{'a', [p.tree.get(), Leaf{p.title.get(), []}]})
	p.grid.set([[5], [6, 7, 8]])
	p.choices.set(['milk', 'water', 'tea'])
}

// deep makes a tree of one leaf in another
fn (mut p Page) deep(levels int) {
	mut leaf := Leaf{'end', []}
	for i in 1 .. levels {
		leaf = Leaf{'${levels - i}', [leaf]}
	}
	p.tree.set(leaf)
}

fn (mut p Page) ask() {
	p.errors.set(['no name'])
	mut ask := &Ask{
		errors: p.errors
	}
	p.asked = ask.view()
	runtime.mount_view(p.asked, 'body')
}

fn (mut p Page) done() {
	p.asked.dispose()
}

fn (mut p Page) swap() {
	p.kids.set(['y', 'z', 'x'])
}
