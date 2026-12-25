// The browser of a native test, as far as page.v goes: an address and a history. The page
// starts at `/`. What a user does with a link is in runtime/user_notd_wasm_browser.v.
module router

__global (
	vcsr_history    []string // the addresses of this page, the first one oldest
	vcsr_history_at int // the one it has
	vcsr_left_for   string
)

// left_for is the address that the user left the app for, or '': a link, or visit(), to what
// the app has no page for. The test goes on with the app as it was.
pub fn left_for() string {
	return vcsr_left_for
}

// forward is the button of the browser: the way back() came from.
pub fn forward() {
	travel(1)
}

// follow is a click on a link to `url`.
pub fn follow(url string) {
	if !url.starts_with('#') { // a place in this page
		host_visit(url, false)
	}
}

// leave is a click on one that the app has nothing to do with.
pub fn leave(url string) {
	vcsr_left_for = url
}

fn host_address() string {
	if vcsr_history.len == 0 {
		vcsr_history << '/'
	}
	return vcsr_history[vcsr_history_at]
}

fn host_visit(url string, replace bool) {
	here := host_address()
	to := resolve(url, here).all_before('#')
	if !has_page(to.all_before('?')) {
		leave(url)
		return
	}
	if replace || to == here {
		vcsr_history[vcsr_history_at] = to
	} else {
		vcsr_history_at++
		vcsr_history.trim(vcsr_history_at)
		vcsr_history << to
	}
	moved()
}

fn host_back() {
	travel(-1)
}

fn travel(steps int) {
	host_address()
	to := vcsr_history_at + steps
	if to >= 0 && to < vcsr_history.len {
		vcsr_history_at = to
		moved()
	}
}

fn host_follow_links() {
}

// resolve is the address that `url` is on a page with the address `here`.
fn resolve(url string, here string) string {
	at := here.all_before('?')
	if url.starts_with('?') {
		return at + url
	}
	path, rest := split_at(if url.starts_with('/') {
		url
	} else {
		at.all_before_last('/') + '/' + url
	})
	mut out := []string{}
	pieces := path.split('/')#[1..]
	for i, piece in pieces {
		if piece == '..' && out.len > 0 {
			out.pop()
		}
		if piece !in ['.', '..'] {
			out << piece
		} else if i == pieces.len - 1 {
			out << ''
		}
	}
	return '/' + out.join('/') + rest
}

// split_at is a path, and what comes after it: the query and the place in the page.
fn split_at(url string) (string, string) {
	i := url.index_any('?#')
	return if i < 0 { url, '' } else { url[..i], url[i..] }
}
