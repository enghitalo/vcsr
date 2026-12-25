// Native entry (mock DOM), so the example also builds and tests without a browser.
module main

fn main() {
	mut t := Todos{}
	v := t.view()
	println(v.html())
	t.sort()
	println(v.html())
	t.toggle(3)
	t.tab.set('done')
	println(v.html())
	t.items.set([]Todo{})
	println(v.html())
}
