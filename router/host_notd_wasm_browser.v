// The browser of a native test, as far as page.v goes: an address and a history. The page
// starts at `/`. What a user does with a link is in runtime/user_notd_wasm_browser.v.
module router

__global (
	vcsr_history    []string // the addresses of this page, the first one oldest
	vcsr_history_at int // the one it has
	vcsr_left_for   string
	vcsr_busy       bool // the page is in the middle of what a user did (see busy)
	vcsr_steps      int // how far back() goes then, once it is done…
	vcsr_steps_from int // …from here
)

// open is a user who opens the app at `url`, with nothing to go back to. The tests of a file
// are all on one page: one that starts with this has nothing from those before it.
pub fn open(url string) {
	vcsr_history = [resolve(url, '/')]
	vcsr_history_at = 0
	vcsr_left_for = ''
	moved()
}

// left_for is the address that the user left the app for, or '': a link, or visit(), to what
// the app has no page for. The test goes on with the app as it was.
pub fn left_for() string {
	return vcsr_left_for
}

// forward is the button of the browser: the way back() came from.
pub fn forward() {
	travel(1)
}

// follow is a click on a link to `url`. The browser leaves for one that is no address, too.
pub fn follow(url string) {
	if !lead(url, false) {
		leave(url)
	}
}

// leave is a click on one that the app has nothing to do with.
pub fn leave(url string) {
	vcsr_left_for = url
}

// busy says that the page starts to handle what a user did, or that it is done with it. The
// browser goes back, or forward, only then.
pub fn busy(starts bool) {
	vcsr_busy = starts
	if !starts && vcsr_steps != 0 {
		vcsr_history_at = vcsr_steps_from
		steps := vcsr_steps
		vcsr_steps = 0
		travel(steps)
	}
}

fn host_address() string {
	return here().all_before('#')
}

fn here() string {
	if vcsr_history.len == 0 {
		vcsr_history << '/'
	}
	return vcsr_history[vcsr_history_at]
}

fn host_visit(url string, replace bool) {
	if !lead(url, replace) {
		eprintln('vcsr: "${url}" is no address to visit')
	}
}

// lead takes the user to `url`, and is false if that is no address.
fn lead(url string, replace bool) bool {
	to := resolve(url, here())
	path, _ := cut(to, '?#')
	at, _ := cut(here(), '?#')
	where := place_of(url)
	if where == .nowhere {
		return false
	}
	if where == .away || (path != at && !has_page(path)) {
		leave(url)
		return true
	}
	if replace || to == here() {
		vcsr_history[vcsr_history_at] = to
	} else {
		vcsr_history_at++
		vcsr_history.trim(vcsr_history_at)
		vcsr_history << to
	}
	moved()
	return true
}

fn host_back() {
	travel(-1)
}

fn travel(steps int) {
	if vcsr_busy {
		if vcsr_steps == 0 {
			vcsr_steps_from = vcsr_history_at
		}
		vcsr_steps += steps
		return
	}
	here()
	to := vcsr_history_at + steps
	if to >= 0 && to < vcsr_history.len {
		vcsr_history_at = to
		moved()
	}
}

fn host_follow_links() {
}

// Place is where an address leads, as far as it says itself.
enum Place {
	here    // on this site
	away    // on another one, or in another program: `mailto:`
	nowhere // the browser cannot go there, or must not: a script
}

fn place_of(url string) Place {
	said := clean(url)
	name, rest := cut(said, ':')
	has_scheme := rest != '' && name != '' && name[0].is_letter()
		&& name.bytes().all(it.is_alnum() || it in [`+`, `-`, `.`])
	scheme := if has_scheme { name.to_lower() } else { '' }
	if scheme == 'javascript' {
		return .nowhere
	}
	if scheme !in ['', 'http', 'https'] {
		return .away
	}
	site := if has_scheme { rest[1..] } else { said }
	if !has_scheme && !(site.len > 1 && is_slash(site[0]) && is_slash(site[1])) {
		return .here
	}
	// the host is after the slashes, and after a user; `[…]` is one written in numbers
	names, _ := cut(site.trim_left('/\\'), '/\\?#')
	host := names.all_after_last('@')
	named := if host.starts_with('[') { host.all_before(']') + ']' } else { host.all_before(':') }
	port := host.all_after(named).trim_string_left(':')
	is_right := named != '' && host.starts_with(named) && port.bytes().all(it.is_digit())
		&& port.int() < 65536
	return if is_right { .away } else { .nowhere }
}

// is_slash reports whether a browser reads the letter as a `/`.
fn is_slash(c u8) bool {
	return c in [`/`, `\\`]
}

// resolve is the address that `url` is on a page with the address `from`, if it is on this
// site: its path, its query and the place in the page.
fn resolve(url string, from string) string {
	said, place := cut(clean(url), '#')
	path, query := cut(said, '?')
	at, asked := cut(from.all_before('#'), '?')
	if path == '' {
		return at + if said == '' { asked } else { query } + place
	}
	whole := if is_slash(path[0]) { path } else { at.all_before_last('/') + '/' + path }
	mut out := []string{}
	pieces := whole.replace('\\', '/').split('/')#[1..]
	for i, piece in pieces {
		dots := piece.to_lower().replace('%2e', '.')
		if dots !in ['.', '..'] {
			out << piece
			continue
		}
		if dots == '..' && out.len > 0 {
			out.pop()
		}
		if i == pieces.len - 1 {
			out << ''
		}
	}
	return '/' + out.join('/') + query + place
}

// clean is a text as a browser reads it for an address.
fn clean(url string) string {
	return url.trim_space().replace_each(['\n', '', '\r', '', '\t', ''])
}

// cut is a text before the first of `marks` in it, and what is there from that on.
fn cut(text string, marks string) (string, string) {
	i := text.index_any(marks)
	return if i < 0 { text, '' } else { text[..i], text[i..] }
}
