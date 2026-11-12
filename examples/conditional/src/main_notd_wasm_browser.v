// Native entry (mock DOM), so the example also builds and tests without a browser.
module main

fn main() {
	mut i := Inbox{}
	v := i.view()
	println(v.html())
	i.receive()
	i.toggle()
	println(v.html())
}
