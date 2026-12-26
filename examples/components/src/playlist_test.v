// The GENERATED code of the five components on the native mock DOM: what a component is
// given follows the page, and what the user does in it reaches the page.
module main

import vcsr.runtime

fn mounted(mut p Playlist) runtime.View {
	dom := p.view()
	runtime.mount_view(dom, '#app') // on_mount() is for components that are on the page
	return dom
}

fn (p &Playlist) stars() []int {
	return p.tracks.peek().map(it.stars)
}

fn test_a_component_shows_what_it_is_given_and_follows_it() {
	mut p := Playlist{}
	dom := mounted(mut p)
	assert dom.count('.song') == 4
	assert dom.count('header .star.on') == 4 // 3.5 on average
	assert dom.count('.song:nth-child(3) .star.on') == 2
	p.rate(3, 5)
	p.rename(3, 'Last bus')
	assert dom.count('.song:nth-child(3) .star.on') == 5
	assert dom.count('.song:nth-child(3) [aria-label="Remove Last bus"]') == 1
}

fn test_an_event_goes_up_to_the_page() {
	mut p := Playlist{}
	dom := mounted(mut p)
	dom.click('.song:nth-child(2) .star:nth-child(1)') // Stars tells Song, and Song the page
	assert p.stars() == [3, 1, 2, 4]
	assert dom.count('header .star.on') == 3
	dom.click('header .star:nth-child(1)') // it is there to be read
	assert p.stars() == [3, 1, 2, 4]
	dom.click('.song:nth-child(1) .remove')
	assert p.stars() == [1, 2, 4]
}

fn test_a_signal_is_shared_with_the_page() {
	mut p := Playlist{}
	dom := mounted(mut p)
	dom.input('.search input', 'harbor')
	assert p.query.peek() == 'harbor' && dom.count('.song') == 2
	p.query.set('zither')
	assert dom.value_of('.search input') == 'zither' && dom.text('.none') == 'No song has “zither” in its title.'
	dom.click('.clear')
	assert p.query.peek() == '' && dom.count('.song') == 4
}

fn test_a_component_has_state_of_its_own() {
	mut p := Playlist{}
	dom := mounted(mut p)
	assert dom.value_of('.song:nth-child(2) .editable') == 'Paper boats' // set by on_mount()
	dom.input('.song:nth-child(2) .editable', 'Paper planes')
	p.sort() // not a click on its button, which would leave the field
	assert dom.value_of('.song:nth-child(1) .editable') == 'Paper planes'
	assert p.tracks.peek()[0].title == 'Paper boats' // the page does not know yet
	dom.press('.song:nth-child(1) .editable', 'Escape')
	assert dom.value_of('.song:nth-child(1) .editable') == 'Paper boats'
	dom.input('.song:nth-child(1) .editable', ' Paper planes ')
	dom.press('.song:nth-child(1) .editable', 'Enter')
	assert p.tracks.peek()[0].title == 'Paper planes'
	dom.input('.song:nth-child(1) .editable', ' ')
	dom.press('.song:nth-child(1) .editable', 'Enter')
	assert p.tracks.peek()[0].title == 'Paper planes'
	assert dom.value_of('.song:nth-child(1) .editable') == 'Paper planes'
}
