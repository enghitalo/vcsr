// The counter on the mock DOM: counter.v, what vcsr generates from its template (`make test`
// writes it first) and the runtime under both.
//
//   v -enable-globals test examples/counter/src/
module main

fn test_a_click_counts() {
	mut c := Counter{}
	dom := c.view()
	assert dom.text('h1') == '0' && dom.text('span') == '0'
	dom.click('button')
	assert dom.text('h1') == '1' && dom.text('span') == '2'
	dom.click('button')
	assert dom.text('h1') == '2' && dom.text('span') == '4'
}
