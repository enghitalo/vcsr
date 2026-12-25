// What a user does on the page of a fixture, done on the native mock DOM: each line of
// its steps.txt is `<action> <selector> [<argument>]`, or `history back` (or `forward`), and
// line n + 1 of its renders.txt is what the page shows after n of them.
// tools/browser-smoke/steps.mjs does the same in Chrome, so the two agree.
module steps

import os
import vcsr.router
import vcsr.runtime

// check does the steps of the fixture in `dir` and compares the page with renders.txt, or
// writes it anew with RENDERS=1 in the environment: read its diff then.
pub fn check(dom runtime.View, dir string) ! {
	lines := os.read_lines(os.join_path(dir, 'steps.txt'))!
	mut now := [shown(dom)]
	for step in lines {
		do_step(dom, step)
		now << shown(dom)
	}
	file := os.join_path(dir, 'renders.txt')
	if os.getenv('RENDERS') != '' {
		os.write_lines(file, now)!
	}
	want := os.read_lines(file)!
	if want.len != now.len {
		return error('${lines.len} steps show ${now.len} pages, and renders.txt has ${want.len}')
	}
	for i, page in now {
		if page != want[i] {
			last := if i > 0 { lines[i - 1] } else { 'the first render' }
			return error('after ${i} steps (${last}):\ngot:      ${page}\nexpected: ${want[i]}')
		}
	}
}

// shown is the markup of the page, then what each form field holds, in one line.
fn shown(dom runtime.View) string {
	return (dom.html() + ' ' + dom.fields().join('|')).replace('\n', '\\n')
}

// do_step does one line of a steps.txt.
pub fn do_step(dom runtime.View, step string) {
	parts := step.split_nth(' ', 3)
	sel, arg := parts[1], parts[2] or { '' }
	match parts[0] {
		'click' {
			dom.click(sel, ...arg.split('+').filter(it != ''))
		}
		'input' {
			dom.input(sel, arg)
		}
		'check' {
			dom.check(sel)
		}
		'uncheck' {
			dom.uncheck(sel)
		}
		'press' {
			dom.press(sel, arg)
		}
		'type' { // a key at a time, in place of what the field holds
			dom.press(sel, 'ctrl+a')
			for key in arg.runes() {
				dom.press(sel, key.str().replace(' ', 'Space'))
			}
		}
		'history' {
			if sel == 'back' {
				router.back()
			} else {
				router.forward()
			}
		}
		else {
			panic('unknown step: ${step}')
		}
	}
}
