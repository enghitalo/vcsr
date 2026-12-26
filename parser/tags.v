module parser

import vcsr.ast

// Tag is a tag in the text of a page.
pub struct Tag {
	attrs []ast.Attr
pub:
	pos  int    // where it is
	name string // in lower case, and `/head` for the one that ends a <head>
}

// attr is the value of an attribute, or '' if the tag does not have it.
pub fn (t &Tag) attr(name string) string {
	for attr in t.attrs {
		if attr.name == name {
			return attr.value
		}
	}
	return ''
}

// tags lists the tags of a page in the order they come, as a browser reads them: there is none
// in a comment, nor in what a script, a style or a title says.
pub fn tags(page string) []Tag {
	mut p := Parser{
		src:  page
		html: true
	}
	mut found := []Tag{}
	for p.pos < p.src.len {
		if p.has('<!--') {
			p.read_comment()
			continue
		}
		if p.src[p.pos] != `<` || !p.starts_markup() {
			p.pos++
			continue
		}
		pos := p.pos
		slash := if p.has('</') { '/' } else { '' }
		p.pos += 1 + slash.len
		name := lower(p.read_name())
		found << Tag{
			pos:   pos
			name:  slash + name
			attrs: p.read_attrs()
		}
		if slash == '' && (name in raw_text_elements || name in rcdata_elements) {
			end := p.find_end_tag(name)
			p.pos = if end < 0 { p.src.len } else { end }
		}
	}
	return found
}

// read_attrs reads what a tag of a page has after its name, and the `>` that ends it.
fn (mut p Parser) read_attrs() []ast.Attr {
	mut attrs := []ast.Attr{}
	for {
		p.skip_ws()
		if p.pos >= p.src.len || p.has('>') {
			p.pos++
			return attrs
		}
		name := lower(p.read_attr_name())
		if name == '' { // a `/`, or a `=` with nothing before it
			p.pos++
			continue
		}
		mut value := ''
		p.skip_ws()
		if p.has('=') {
			p.pos++
			p.skip_ws()
			// (a quote with no end takes the rest of the page, and the browser has no tag there)
			value = p.read_attr_value() or { return [] }
		}
		attrs << ast.Attr{
			name:  name
			value: decode_attr_entities(value)
		}
	}
	return attrs
}
