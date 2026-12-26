// What a browser does not leave where a template has it.
//
// The browser reads the HTML of a template with its own parser, which never says that
// something is wrong: it ends a <p> where a <div> begins, puts a <tbody> around the rows of
// a <table>, and takes out of the table what is not a part of it. Then the page is not that
// of the template, and what a binding looks for is somewhere else. So here all of that is an
// error, with the line. What is under an @if or a @for is read by itself and put in its place
// afterwards, so only what comes along with an element counts.
//
// The rules are those of "The rules for parsing tokens in HTML content" in the HTML standard.
// testdata/template-edges asks Chrome if they are true.
module parser

import vcsr.ast

// Open is an element that has not ended yet.
struct Open {
	tag     string // lowercase
	pos     int
	foreign bool // of SVG or MathML
	html    bool // and it holds HTML (see holds_html)
}

const headings = ['h1', 'h2', 'h3', 'h4', 'h5', 'h6']

// ends_p has the elements that a <p> ends for.
const ends_p = ['address', 'article', 'aside', 'blockquote', 'center', 'dd', 'details', 'dialog',
	'dir', 'div', 'dl', 'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2',
	'h3', 'h4', 'h5', 'h6', 'header', 'hgroup', 'hr', 'li', 'listing', 'main', 'menu', 'nav', 'ol',
	'p', 'plaintext', 'pre', 'search', 'section', 'summary', 'table', 'ul', 'xmp']

// scopes are the elements that keep what is in them from ending something around them.
const scopes = ['applet', 'caption', 'table', 'td', 'th', 'marquee', 'object', 'template', 'select']

// special has the elements in which an <li>, a <dt> or a <dd> does not end one around them.
const special = ['applet', 'article', 'aside', 'blockquote', 'button', 'caption', 'center', 'dd',
	'details', 'dir', 'dl', 'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2',
	'h3', 'h4', 'h5', 'h6', 'header', 'hgroup', 'li', 'listing', 'main', 'marquee', 'menu', 'nav',
	'noscript', 'object', 'ol', 'pre', 'section', 'select', 'summary', 'table', 'td', 'template',
	'th', 'ul']

// unended are the elements that can be left without an end tag, so that another one ends them.
const unended = ['dd', 'dt', 'li', 'optgroup', 'option', 'p', 'rb', 'rp', 'rt', 'rtc']

// table_parts are the elements that have to be right inside a certain other one.
const table_parts = {
	'caption':  ['table']
	'colgroup': ['table']
	'thead':    ['table']
	'tbody':    ['table']
	'tfoot':    ['table']
	'tr':       ['tbody', 'thead', 'tfoot']
	'td':       ['tr']
	'th':       ['tr']
	'col':      ['colgroup']
}

// ends_svg has the elements of HTML that an <svg> or a <math> ends for.
const ends_svg = ['b', 'big', 'blockquote', 'body', 'br', 'center', 'code', 'dd', 'div', 'dl',
	'dt', 'em', 'embed', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'hr', 'i', 'img', 'li', 'listing',
	'menu', 'meta', 'nobr', 'ol', 'p', 'pre', 'ruby', 's', 'small', 'span', 'strike', 'strong',
	'sub', 'sup', 'table', 'tt', 'u', 'ul', 'var']

// check_nesting finds what a browser would not leave in its place. `open` is what the node is in.
fn (p &Parser) check_nesting(node ast.Node, open []Open) ! {
	if node.kind == .text && open.len > 0 && node.text.trim_space() != '' {
		top := open.last()
		if top.tag == 'table' || (top.tag in table_parts && top.tag !in ['caption', 'td', 'th']) {
			return error('text cannot be right inside the <${top.tag}> at ${p.at(top.pos)}: a browser puts it before the table')
		}
	}
	if node.kind != .element {
		return
	}
	mut around := open.clone()
	if node.cond != none || node.each != none || node.is_else {
		around = []
	}
	if why := p.misplaced(node, around) {
		return error('<${node.tag}> at ${p.at(node.pos)} ${why}')
	}
	around << Open{
		tag:     lower(node.tag)
		pos:     node.pos
		foreign: node.foreign
		html:    node.foreign && holds_html(node)
	}
	for child in node.children {
		p.check_nesting(child, around)!
	}
}

// misplaced says why the element cannot be there, for a message that begins with it.
fn (p &Parser) misplaced(node ast.Node, open []Open) ?string {
	tag := lower(node.tag)
	if open.len > 0 && open.last().foreign && !open.last().html {
		if tag in ends_svg
			|| (tag == 'font' && node.attrs.any(lower(it.name) in ['color', 'face', 'size'])) {
			mut whole := 'svg'
			for o in open {
				whole = if o.tag in ['svg', 'math'] { o.tag } else { whole }
			}
			return 'is not an element of <${whole}>: a browser ends that one there'
		}
		return none
	}
	if node.foreign && tag !in ['svg', 'math'] {
		return none // the root of a component that is a part of a picture
	}
	if tag in ['html', 'head', 'body', 'frame', 'frameset'] {
		return 'is of the page around the app (index.html)'
	}
	if tag == 'image' {
		return 'is an <img> for a browser: write that'
	}
	if open.len == 0 {
		return none
	}
	top := open.last()
	if parents := table_parts[tag] {
		return if top.tag in parents || top.tag == 'template' {
			none
		} else {
			'has to be right inside a ${parents.map('<${it}>').join(' or a ')}'
		}
	}
	if top.tag == 'table' || (top.tag in table_parts && top.tag !in ['caption', 'td', 'th']) {
		hidden := tag == 'input'
			&& node.attrs.any(lower(it.name) == 'type' && lower(it.value) == 'hidden')
		if tag == 'template' || (top.tag != 'colgroup' && (hidden || tag in ['script', 'style'])) {
			return none
		}
		return 'cannot be right inside the <${top.tag}> at ${p.at(top.pos)}: a browser puts it before the table'
	}
	if other := ended(tag, open) {
		return 'cannot be in the <${other.tag}> at ${p.at(other.pos)}: a browser ends that one first'
	}
	return none
}

// ended is the element around it that a browser ends to begin `tag`, if there is one. (A <form>
// in another one, and what a <select> cannot have, are left out instead, which is no better.)
fn ended(tag string, open []Open) ?Open {
	if tag in ends_p {
		if p := nearest(open, ['p'], scopes) {
			return p
		}
	}
	top := open.last()
	match tag {
		'h1', 'h2', 'h3', 'h4', 'h5', 'h6' {
			return if top.tag in headings { top } else { none }
		}
		'li' {
			return nearest(open, ['li'], special)
		}
		'dd', 'dt' {
			return nearest(open, ['dd', 'dt'], special)
		}
		'a', 'button', 'nobr' {
			return nearest(open, [tag], scopes)
		}
		'input', 'select' {
			return nearest(open, ['select'], scopes)
		}
		'form' {
			forms := open.filter(it.tag == 'form')
			return if forms.len > 0 && !open.any(it.tag == 'template') {
				forms.last()
			} else {
				none
			}
		}
		'option', 'optgroup', 'hr', 'rb', 'rtc', 'rt', 'rp' {
			whole := if tag.starts_with('r') { 'ruby' } else { 'select' }
			if nearest(open, [whole], scopes) == none {
				return if tag.starts_with('opt') && top.tag == 'option' { top } else { none }
			}
			stays := match tag {
				'option' { 'optgroup' }
				'rt', 'rp' { 'rtc' }
				else { '' }
			}
			return if top.tag in unended && top.tag != stays { top } else { none }
		}
		else {
			return none
		}
	}
}

// nearest is the innermost of the open elements with one of the tags, if nothing that keeps
// it out of reach is closer: one of `walls`, or what holds HTML inside an <svg> or a <math>.
fn nearest(open []Open, tags []string, walls []string) ?Open {
	for i := open.len - 1; i >= 0; i-- {
		o := open[i]
		if o.tag in tags && !o.foreign {
			return o
		}
		if o.html || o.tag in walls || (o.tag == 'button' && tags == ['p']) {
			return none
		}
	}
	return none
}
