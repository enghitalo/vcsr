// Reaching into a native view the way a browser test reaches into the page: by
// CSS selector. Rows come and go, so a test cannot name their nodes by slot
// index; `view.dispatch('.todo:nth-child(2) button', 'click')` is what
// `page.click(…)` is in Chrome.
//
// The selectors are the small subset tests need: `tag`, `#id`, `.class`,
// `[attr]`, `[attr=value]`, `:nth-child(n)`, joined by a space (descendant) or
// `>` (child). Anything else panics, so a typo is not a silent miss.
module runtime

// Compound is one step of a selector: what a node must be.
struct Compound {
mut:
	tag     string // '' = any element
	id      string
	classes []string
	attrs   []AttrTest
	nth     int  // :nth-child(n); 0 = any
	child   bool // joined to the step before it by `>`, not by a space
}

struct AttrTest {
	name      string
	value     string
	has_value bool
}

// count is how many elements of the view match `sel`.
pub fn (v View) count(sel string) int {
	return v.find_all(sel).len
}

// dispatch fires `event` on the first element that matches `sel`, and nothing else: it
// bubbles to the handlers of its ancestors. It returns false if one of them prevented
// what the browser does by itself. For what a user does, see user_notd_wasm_browser.v.
pub fn (v View) dispatch(sel string, event string) bool {
	settle(true)
	allowed := fire(v.find(sel), name: event)
	settle(false)
	return allowed
}

// is_on reports whether the checkbox, the radio button or the option that matches `sel` is
// on.
pub fn (v View) is_on(sel string) bool {
	return v.find(sel).is_on()
}

// focus moves the focus to the first element that matches `sel`. The node that
// had it is blurred, and so is this one if it is later taken off the page.
pub fn (v View) focus(sel string) {
	settle(true)
	focus(v.find(sel))
	settle(false)
}

// value_of is the form value of the first element that matches `sel`.
pub fn (v View) value_of(sel string) string {
	return v.find(sel).holds()
}

// fields is what the user sees in each form field of the view, in document order: its
// value, or `on` or `off` for a checkbox and a radio button.
pub fn (v View) fields() []string {
	return unsafe { &Node(v.root) }.all(['input', 'select', 'textarea']).map(match true {
		!it.is_box() { it.holds() }
		it.is_on() { 'on' }
		else { 'off' }
	})
}

// text is the textContent of the first element that matches `sel`.
pub fn (v View) text(sel string) string {
	return v.find(sel).text_content()
}

// find is the first element that matches `sel`, in document order. None is a
// failed test, as a click on a missing element is in the browser.
fn (v View) find(sel string) &Node {
	all := v.find_all(sel)
	if all.len == 0 {
		panic('vcsr: no element matches `${sel}` in ${v.html()}')
	}
	return all[0]
}

fn (v View) find_all(sel string) []&Node {
	steps := parse_selector(sel)
	mut out := []&Node{}
	collect(unsafe { &Node(v.root) }, steps, mut out)
	return out
}

fn collect(n &Node, steps []Compound, mut out []&Node) {
	if n.is_text || n.is_comment {
		return
	}
	if n.matches(steps, steps.len - 1) {
		out << n
	}
	for ch in n.children {
		collect(ch, steps, mut out)
	}
}

// matches reports whether `n` is what steps[..k + 1] select: it is steps[k],
// and its parent (`>`) or some ancestor (a space) is what the steps before select.
fn (n &Node) matches(steps []Compound, k int) bool {
	if !n.is(steps[k]) {
		return false
	}
	if k == 0 {
		return true
	}
	mut p := n.parent
	if steps[k].child {
		return p != unsafe { nil } && p.matches(steps, k - 1)
	}
	for p != unsafe { nil } {
		if p.matches(steps, k - 1) {
			return true
		}
		p = p.parent
	}
	return false
}

fn (n &Node) is(c Compound) bool {
	if c.tag != '' && n.tag != c.tag {
		return false
	}
	if c.id != '' && (n.attrs['id'] or { '' }) != c.id {
		return false
	}
	have := (n.attrs['class'] or { '' }).fields()
	if c.classes.any(it !in have) {
		return false
	}
	for a in c.attrs {
		if a.name !in n.attrs || (a.has_value && n.attrs[a.name] != a.value) {
			return false
		}
	}
	return c.nth == 0 || n.element_index() == c.nth
}

// all is the elements in the node that have one of `tags`, or any if there is none, in
// document order.
fn (n &Node) all(tags []string) []&Node {
	mut out := []&Node{}
	for ch in n.children {
		if ch.tag in tags || (tags.len == 0 && ch.tag != '') {
			out << ch
		}
		out << ch.all(tags)
	}
	return out
}

// closest is the innermost of the node and what it is in that has one of `tags`, or nil.
fn (n &Node) closest(tags []string) &Node {
	mut cur := unsafe { n }
	for cur != unsafe { nil } && cur.tag !in tags {
		cur = cur.parent
	}
	return cur
}

// top is the root of the tree the node is in.
fn (n &Node) top() &Node {
	mut cur := unsafe { n }
	for cur.parent != unsafe { nil } {
		cur = cur.parent
	}
	return cur
}

// element_index is the node's place among its parent's element children, from 1.
fn (n &Node) element_index() int {
	if n.parent == unsafe { nil } {
		return 1
	}
	mut i := 0
	for ch in n.parent.children {
		if ch.is_text || ch.is_comment {
			continue
		}
		i++
		if voidptr(ch) == voidptr(n) {
			break
		}
	}
	return i
}

fn (n &Node) text_content() string {
	if n.is_text {
		return n.text
	}
	mut s := ''
	for ch in n.children {
		if !ch.is_comment {
			s += ch.text_content()
		}
	}
	return s
}

fn parse_selector(sel string) []Compound {
	mut steps := []Compound{}
	mut cur := Compound{}
	mut open := false // `cur` has something in it
	mut i := 0
	for i < sel.len {
		c := sel[i]
		if c == ` ` || c == `>` {
			if open {
				steps << cur
				cur = Compound{}
				open = false
			}
			if c == `>` {
				cur.child = true
			}
			i++
			continue
		}
		open = true
		if c == `[` {
			end := sel.index_after(']', i) or { panic('vcsr: unclosed `[` in selector `${sel}`') }
			name, value := sel[i + 1..end].split_once('=') or { sel[i + 1..end], '' }
			cur.attrs << AttrTest{
				name:      name
				value:     value.trim('"\'')
				has_value: sel[i + 1..end].contains('=')
			}
			i = end + 1
			continue
		}
		if c == `:` {
			if !sel[i..].starts_with(':nth-child(') {
				panic('vcsr: unsupported selector `${sel}`')
			}
			end := sel.index_after(')', i) or { panic('vcsr: unclosed `(` in selector `${sel}`') }
			cur.nth = sel[i + ':nth-child('.len..end].int()
			i = end + 1
			continue
		}
		start := if c == `#` || c == `.` { i + 1 } else { i }
		mut end := start
		for end < sel.len && sel[end] !in [` `, `>`, `#`, `.`, `[`, `:`] {
			end++
		}
		word := sel[start..end]
		if c == `#` {
			cur.id = word
		} else if c == `.` {
			cur.classes << word
		} else {
			cur.tag = word
		}
		i = end
	}
	if open {
		steps << cur
	}
	if steps.len == 0 {
		panic('vcsr: empty selector')
	}
	return steps
}
