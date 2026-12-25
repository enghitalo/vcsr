// The GENERATED code of the app on the native mock DOM, which has an address and a history
// too: a click on a link shows its page. Everything here is one visit, from page to page.
module main

import vcsr.router
import vcsr.runtime

fn test_a_visit() {
	mut a := App{}
	dom := a.view()
	runtime.mount_view(dom, '#app')
	assert dom.text('h1') == 'All recipes' && dom.count('.dishes li') == 6

	dom.click('nav a:nth-child(4)')
	assert router.path() == '/for/dinner' && dom.text('h1') == 'For dinner'
	assert dom.count('.dishes li') == 2 && dom.text('nav [aria-current="true"]') == 'Dinner'

	dom.input('input', 'pasta')
	assert router.query('q') == 'pasta' && dom.count('.dishes li') == 1
	router.back()
	assert router.path() == '/' && dom.value_of('input') == ''
	router.forward()
	assert dom.value_of('input') == 'pasta'
	dom.input('input', 'pizza & co')
	assert router.query('q') == 'pizza & co' && dom.count('.dishes li') == 0
	assert dom.text('p') == 'No recipe here has “pizza & co” in its name.'
	dom.press('input', 'Enter')
	assert router.path() == '/for/dinner' // there is none to open
	dom.input('input', 'pasta')
	dom.press('input', 'Enter')
	assert router.path() == '/recipes/lemon-pasta' && dom.text('h1') == 'Lemon pasta'

	assert dom.text('.needs li span') == '200 g'
	dom.click('.less')
	dom.click('.less') // for less than one, there is no recipe
	assert dom.text('.needs li span') == '100 g'
	dom.click('.keep')
	dom.click('.after')
	assert router.path() == '/recipes/pancakes' && dom.text('.needs li span') == '60 g'
	dom.click('.keep')
	assert dom.text('.saved b') == '2'
	dom.click('.before')
	dom.click('.keep')
	dom.click('.saved')
	assert dom.count('.dishes li') == 1 && dom.text('.dishes b') == 'Pancakes'

	router.visit('/recipes/stone-soup')
	assert dom.text('code') == '/recipes/stone-soup' && dom.count('article') == 0
	router.visit('/no/such/page')
	assert dom.text('code') == '/no/such/page'
}
