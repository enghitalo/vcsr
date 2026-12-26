// The routes of an app: which of its components an address shows.
//
//	{"path": "/", "component": "Home"}
//	{"path": "/recipes/:id", "component": "Recipe"}
//	{"path": "/*", "component": "NotFound"}
//
// app.json has them in order, and the first one that takes an address has it. vcsr makes a
// component of them, `Routes`, which shows the page of the address (component/routes.v).
//
// This file is what the build and the page share; page.v is what the page does with it.
module router

// Route is one of the routes in app.json.
pub struct Route {
pub:
	path      string // its parts are texts, parameters (`:id`), and `*` at the end, for all that is left
	component string
	lazy      bool
pub mut:
	params []string // the names of its parameters (see plan)
}

// check is an error if one of the routes could not work, or would never have its turn.
pub fn check(routes []Route) ! {
	for i, r in routes {
		if !r.path.starts_with('/') {
			return error('the route "${r.path}" does not start with /')
		}
		if r.component == '' {
			return error('the route ${r.path} has no component')
		}
		if r.path.contains_any('?#') {
			return error('the route ${r.path} is a path: what comes after ? is for router.query()')
		}
		written := parts(r.path)
		all := read(r.path)
		for k, part in all {
			if part == Part{} {
				return error('the route ${r.path} has nothing between two /')
			}
			if part.kind == .text && part.text in ['.', '..'] {
				return error('the route ${r.path}: the browser takes a `${part.text}` out of an address')
			}
			if written[k].contains('*') && (part.kind != .rest || k < all.len - 1) {
				return error('the route ${r.path}: * stands alone, at the end')
			}
			if part.kind == .param && (part.text == '' || part in all[..k]) {
				return error('the route ${r.path}: each parameter has a name of its own')
			}
		}
		for before in routes[..i] {
			if covers(read(before.path), all) {
				return error('the route ${r.path} never has its turn: ${before.path} is before it, and takes the same addresses')
			}
		}
	}
}

// Part is a piece of a route, between two slashes.
struct Part {
	kind PartKind
	text string // what an address has there, or the name of the parameter
}

enum PartKind {
	text
	param // `:id`, for whatever the address has there
	rest  // `*`, for all that is left
}

// read gives the parts of a route. A text in it can be written as in an address: `/caf%C3%A9`.
fn read(path string) []Part {
	return parts(path).map(match true {
		it == '*' { Part{ kind: .rest } }
		it.starts_with(':') { Part{ kind: .param, text: it[1..] } }
		else { Part{ text: decode(it) } }
	})
}

// params are the names of the parameters of a route: `id`, in `/recipes/:id`.
pub fn params(path string) []string {
	return read(path).filter(it.kind == .param).map(it.text)
}

// parts are the pieces of a path between its slashes. One more slash at the end says nothing.
fn parts(path string) []string {
	inside := path.trim_string_left('/').trim_string_right('/')
	return if inside == '' { [] } else { inside.split('/') }
}

// takes reports whether a route has the address, given as the texts between its slashes.
fn takes(route []Part, address []string) bool {
	for i, part in route {
		if part.kind == .rest {
			return true
		}
		if i >= address.len || address[i] == '' || (part.kind == .text && part.text != address[i]) {
			return false
		}
	}
	return route.len == address.len
}

// covers reports whether the route `a` has every address that `b` would have.
fn covers(a []Part, b []Part) bool {
	for i, part in a {
		if part.kind == .rest {
			return true
		}
		if i >= b.len || b[i].kind == .rest || (part.kind == .text && part != b[i]) {
			return false
		}
	}
	return a.len == b.len
}

// encode writes a text as an address can have it, in its path or in its query:
//
//	router.visit('?q=${router.encode(text)}')
//
// A dot too, though an address can have one: a server takes `/recipes/v1.2` for a file.
pub fn encode(text string) string {
	mut out := []u8{cap: text.len}
	for c in text.bytes() {
		if c.is_alnum() || c in [`-`, `_`, `~`] {
			out << c
		} else {
			out << '%${c:02X}'.bytes()
		}
	}
	return out.bytestr()
}

// decode reads what an address has for a character that it can't have: `%C3%A9` is é.
fn decode(text string) string {
	if !text.contains('%') {
		return text
	}
	mut out := []u8{cap: text.len}
	for i := 0; i < text.len; i++ {
		if text[i] == `%` && i + 2 < text.len && text[i + 1].is_hex_digit()
			&& text[i + 2].is_hex_digit() {
			out << u8(('0x' + text[i + 1..i + 3]).int())
			i += 2
		} else {
			out << text[i]
		}
	}
	return out.bytestr()
}
