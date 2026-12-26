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
// It is a signal: what shows it, or reads it in an effect or for a prop, follows it.
module router

import vcsr

__global (
	vcsr_address &vcsr.Signal[string] // the path and the query, as the browser writes them
	vcsr_pages   &Pages
)

// address is the signal that has the address of the page.
fn address() &vcsr.Signal[string] {
	if vcsr_address == unsafe { nil } {
		vcsr_address = vcsr.signal(host_address())
	}
	return vcsr_address
}

// path is the path of the page's address, as text: `/recipes/2`, `/pão`. A `/` that is part
// of a name (`%2F`) looks like the others here; the parameter of a page has the name alone.
pub fn path() string {
	return '/' + parts(address().get().all_before('?')).map(decode(it)).join('/')
}

// query is what the address says of `name` after its `?`, or ''.
pub fn query(name string) string {
	_, said := address().get().split_once('?') or { return '' }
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
// showing that; else the browser loads it.
pub fn visit(url string, how Visit) {
	host_visit(url, how.replace)
}

// back takes the user to where they were before, as the button of the browser does.
pub fn back() {
	host_back()
}

// moved is for the host to say that the address is another one.
fn moved() {
	now := host_address()
	mut seen := address()
	if now != seen.peek() {
		seen.set(now)
	}
}

// has_page reports whether one of the routes takes the path.
fn has_page(path string) bool {
	return vcsr_pages != unsafe { nil } && vcsr_pages.find(parts(path).map(decode(it))) >= 0
}

// Pages is the routes of the app, and which of them the address has.
@[heap]
pub struct Pages {
	routes [][]string // the parts of each
mut:
	address string // that `now` is of
	now     int = -1
	said    [][]string // the parts of the last address of each route
}

// pages is for the component that vcsr writes, `Routes`. From here on, a link to one of the
// routes shows its page, with no load.
pub fn pages(routes []string) &Pages {
	is_first := vcsr_pages == unsafe { nil }
	vcsr_pages = &Pages{
		routes: routes.map(parts(it).map(decode(it)))
		said:   [][]string{len: routes.len}
	}
	if is_first {
		host_follow_links()
	}
	return vcsr_pages
}

// shown is which of the routes the address has, or -1.
pub fn (mut p Pages) shown() int {
	now := address().get()
	if now != p.address {
		p.address = now
		said := parts(now.all_before('?')).map(decode(it))
		p.now = p.find(said)
		if p.now >= 0 {
			p.said[p.now] = said
		}
	}
	return p.now
}

// param is what the address says for `:name` of the route `at`. The page of a route that is
// not shown any more goes with what it had.
pub fn (mut p Pages) param(at int, name string) string {
	p.shown()
	return p.said[at][p.routes[at].index(':' + name)]
}

fn (p &Pages) find(said []string) int {
	for i, route in p.routes {
		if takes(route, said) {
			return i
		}
	}
	return -1
}
