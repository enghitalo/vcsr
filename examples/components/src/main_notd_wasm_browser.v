// Native entry (mock DOM), so the example also builds and tests without a browser.
module main

fn main() {
	mut p := Playlist{}
	v := p.view()
	println(v.html())
	p.sort()
	p.query.set('harbor')
	println(v.html())
}
