// Native entry (mock DOM), so the example also builds and tests without a browser.
module main

fn main() {
	mut b := Booking{}
	v := b.view()
	v.input('.name', 'Ana')
	v.check('.place:nth-child(3) input')
	println(v.html())
	v.click('.book')
	println(v.html())
}
