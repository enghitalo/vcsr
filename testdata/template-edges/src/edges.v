// Edges — the template language's edge cases in one component. The native test
// (edges_test.v) and the Chrome check (../check.mjs) both compare its render
// with ../expected.html, so the mock DOM and the browser must agree.
module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Edges {
mut:
	open  &Signal[bool]     = signal(true)
	items &Signal[[]string] = signal(['a', 'b'])
	first &Signal[string]   = signal('Ada')
	last  &Signal[string]   = signal('Lovelace')
	msg   &Signal[string]   = signal('')
	price &Signal[f64]      = signal(3.14159)
	n     &Signal[int]      = signal(255)
	code  &Signal[string]   = signal('x := 1')
	type  string            = 'search'
	css   &Signal[string]   = signal('teal')
	word  &Signal[string]   = signal('')
	log   &Signal[string]   = signal('')
	lang  &Signal[string]   = signal('pt')
	deep  &Signal[string]   = signal('pt')
	tags  &Signal[[]string] = signal(['t'])
	q     &Signal[string]   = signal('')
	count &Signal[int]      = signal(0)
	edit  &Signal[bool]     = signal(true)
	jobs  &Signal[[]string] = signal(['j', 'k'])
	at    &Signal[int]      = signal(1)
	busy  &Signal[bool]     = signal(true)
}

fn (mut e Edges) toggle() {
	e.open.set(!e.open.get())
}

fn (mut e Edges) add() {
	mut xs := e.items.get().clone()
	xs << 'c'
	e.items.set(xs)
}

// typed runs on @input: @bind has already written the new value
fn (mut e Edges) typed() {
	e.log.set('typed ${e.word.get()}')
}

fn (mut e Edges) counted() {
	e.count.set(e.count.get() + 1)
}

// go is named like a V keyword
fn (mut e Edges) go(path string) {
	e.msg.set(path)
}
