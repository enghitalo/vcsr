// The address of the page, and what an app does with it:
//
//	import vcsr.router
//
//	router.path()                                // `/recipes/2`
//	router.query('sort')                         // `name`, in /recipes?sort=name
//	router.visit('/recipes/3')                   // as a link to it does
//	router.visit('?sort=time', replace: true)    // with no way back to the one before
//	router.back()
//
// What the address says is in signals: what shows it, or reads it in an effect or for a
// prop, follows it.
module router

import vcsr { Signal }

__global (
	vcsr_address &Address
	vcsr_pages   &Pages
)

// Address is what an app asks of the address of the page. Each thing is a signal of its own:
// what reads the text of a search does not run again when only the order of the list changes.
@[heap]
struct Address {
	path &Signal[string]
mut:
	url     string                     // the path and the query, as the browser writes them
	queries map[string]&Signal[string] // by name
}

// address is that of the page. From the first time that it is asked for, the app follows it:
// a link to one of its pages, and the buttons of the browser, load nothing.
fn address() &Address {
	if vcsr_address == unsafe { nil } {
		url := host_address()
		vcsr_address = &Address{
			url:  url
			path: vcsr.signal(path_of(url))
		}
		host_follow_links()
	}
	return vcsr_address
}

// path is the path of the page's address, as text: `/recipes/2`, `/pão`. A `/` that is part
// of a name (`%2F`) looks like the others here; the parameter of a page has the name alone.
pub fn path() string {
	return address().path.get()
}

// query is what the address says of `name` after its `?`, or ''.
pub fn query(name string) string {
	mut a := address()
	said := a.queries[name] or {
		made := vcsr.signal(query_of(a.url, name))
		a.queries[name] = made
		made
	}
	return said.get()
}

// texts are what a path has between its slashes, as text.
fn texts(path string) []string {
	return parts(path).map(decode(it))
}

fn path_of(url string) string {
	return '/' + texts(url.all_before('?')).join('/')
}

fn query_of(url string, name string) string {
	_, said := url.split_once('?') or { return '' }
	for pair in said.split('&') {
		key, value := pair.split_once('=') or { pair, '' }
		if decode(key.replace('+', ' ')) == name {
			return decode(value.replace('+', ' '))
		}
	}
	return ''
}

// Visit is how a page is visited.
@[params]
pub struct Visit {
pub:
	replace bool // in place of the address there is now: the way back does not go by it
}

// visit takes the user to `url`, as a link to it does: if the app has a page for it, by
// showing that; else the browser loads it. A text that is no address leads nowhere, and so
// does one that is a script (`javascript:…`), as it may come from a link that someone else
// wrote: `router.visit(router.query('next'))`.
pub fn visit(url string, how Visit) {
	address()
	host_visit(url, how.replace)
}

// back takes the user to where they were before, as the button of the browser does: once the
// page is done with what it is doing.
pub fn back() {
	host_back()
}

// moved is for the host to say that the address is another one.
fn moved() {
	mut a := address()
	a.url = host_address()
	vcsr.change_begin() // all of it is one change
	tell(a.path, path_of(a.url))
	for name, said in a.queries {
		tell(said, query_of(a.url, name))
	}
	if vcsr_pages != unsafe { nil } {
		vcsr_pages.follow(a.url)
	}
	vcsr.change_end()
}

// tell writes what is there now, if that is something else.
fn tell[T](said &Signal[T], now T) {
	if said.peek() != now {
		said.set(now)
	}
}

// has_page reports whether one of the routes takes the path.
fn has_page(path string) bool {
	return vcsr_pages != unsafe { nil } && vcsr_pages.find(texts(path)) >= 0
}

// Pages is the routes of the app, and which of them the address has.
@[heap]
pub struct Pages {
	routes [][]Part
	now    &Signal[int]                 // the one that is shown, or -1
	said   []map[string]&Signal[string] // of each route, what its last address says for its parameters
}

// pages is for the component that vcsr writes, `Routes`: these are the routes of the app.
pub fn pages(routes []string) &Pages {
	mut said := []map[string]&Signal[string]{cap: routes.len}
	for route in routes {
		mut by_name := map[string]&Signal[string]{}
		for name in params(route) {
			by_name[name] = vcsr.signal('')
		}
		said << by_name
	}
	vcsr_pages = &Pages{
		routes: routes.map(read(it))
		now:    vcsr.signal(-1)
		said:   said
	}
	vcsr_pages.follow(address().url)
	return vcsr_pages
}

// shown is which of the routes the address has, or -1.
pub fn (p &Pages) shown() int {
	return p.now.get()
}

// param is what the address says for `:name` of the route `at`. The page of a route that is
// not shown any more goes with what it had.
pub fn (p &Pages) param(at int, name string) string {
	said := p.said[at][name] or { return '' }
	return said.get()
}

fn (p &Pages) follow(url string) {
	said := texts(url.all_before('?'))
	at := p.find(said)
	if at >= 0 {
		for i, part in p.routes[at] {
			if part.kind == .param {
				tell(p.said[at][part.text] or { continue }, said[i])
			}
		}
	}
	tell(p.now, at)
}

// find is the first route that has the address, given as the texts between its slashes, or -1.
fn (p &Pages) find(said []string) int {
	for i, route in p.routes {
		if takes(route, said) {
			return i
		}
	}
	return -1
}
