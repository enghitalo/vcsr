// Phase 02 — Slot extraction: AST → static HTML skeleton + slot table.
//
// Splits a parsed template into (a) a STATIC HTML string with the dynamic
// content emptied out (this is what gets embedded in the WASM data segment and
// registered once as a <template>), and (b) a SLOT TABLE describing where the
// dynamic holes are: an element-child-index `path` from the clone root, the slot
// `kind`, and the driving expression. Plain V; consumes the phase-01 AST.
module slots

import vcsr.ast
import vcsr.parser

pub enum SlotKind {
	text    // patch an element's textContent, or the text node at an anchor
	attr    // patch an attribute (`name`)
	flag    // a boolean attribute (`name`): there while `expr` is true
	value   // :value of a form field: what it shows follows `expr`
	event   // addEventListener(`name`)
	bind    // two-way bind to `target_expr`
	cond    // @if: an anchor comment; `row` (or one of `elses`) renders before it
	list    // @for: `row` is the per-item sub-template, keyed by `key_expr`
	toggle  // class:name: class `name` is on while `expr` is true
	classes // :class: the classes `expr` names are added beside the static ones
	child   // a child component: an anchor comment; the view of `child` renders before it
}

// TextPart is one piece of a text slot: literal text, or an expression whose
// value is rendered in its place.
pub struct TextPart {
pub:
	is_expr bool
	text    string // the literal text, or the expression source
}

// boolean_attributes are the HTML attributes that count by being there or not, whatever
// their value: `disabled="false"` disables. (`indeterminate` is a property only, and
// follows the same rule.) For any other, a bool is the text `true` or `false`, which is
// what `aria-expanded` and `draggable` want.
pub const boolean_attributes = ['allowfullscreen', 'async', 'autofocus', 'autoplay', 'checked',
	'controls', 'default', 'defer', 'disabled', 'formnovalidate', 'hidden', 'indeterminate', 'inert',
	'ismap', 'itemscope', 'loop', 'multiple', 'muted', 'nomodule', 'novalidate', 'open', 'playsinline',
	'readonly', 'required', 'reversed', 'selected']

// is_flag reports whether a bound attribute of `node` is there or not, as its expression
// says. An SVG or MathML element has none that is.
pub fn is_flag(node ast.Node, name string) bool {
	return !node.foreign && name.to_lower() in boolean_attributes
}

// ANCHORS. Some holes aren't an element: a conditional block, a list, or an
// interpolation that sits between element children. Each leaves an empty
// comment `<!---->` in the skeleton (user comments never reach the skeleton, so
// every comment there is an anchor), and its slot is addressed as `path` (the
// container element) + `anchor` (which of the container's comment children).
// A child component leaves one too, where its view goes: its tag never reaches the
// browser's parser, which would read `<Link>` as a void <link>.
pub const anchor_html = '<!---->'

pub struct SlotDesc {
pub mut:
	kind        SlotKind
	path        []int // element-child-index path from the clone root
	anchor      int = -1 // >= 0: the slot is the container's anchor-th comment child
	name        string           // attr/event name
	expr        string           // :attr, class:name or :class expression
	parts       []TextPart       // text slots: literal text + expressions, concatenated
	target_expr string           // @bind target
	cond_expr   string           // @if condition
	source_expr string           // @for source (the `items` in `item in items`)
	item_name   string           // @for: what the row calls its item ('' if it does not ask)
	index_name  string           // @for: what it calls the item's index ('' if it does not ask)
	key_expr    string           // @for :key
	pos         int              // @for: where its element starts in the template
	handler     string           // @event handler expression
	modifiers   []string         // @event modifiers, e.g. ['prevent']
	keys        []string         // @event: the keys it is for, e.g. ['Enter'] (none: any)
	row         CompiledTemplate // sub-template for cond/list
	elses       []ElseBranch     // @if: the @else-if / @else branches that follow it
	child       ast.Node         // a child component: its tag, props and events
}

// ElseBranch is one @else-if (`cond_expr` set) or @else (`cond_expr` empty)
// branch of an @if slot.
pub struct ElseBranch {
pub:
	cond_expr string
	row       CompiledTemplate
}

// text_exprs lists the expressions a text slot renders.
pub fn (s SlotDesc) text_exprs() []string {
	return s.parts.filter(it.is_expr).map(it.text)
}

// CompiledTemplate is a component's template, or a row's. One whose root is a child
// component has no markup: only the anchor and the slot of the child, whose view is its
// view too (see is_child).
pub struct CompiledTemplate {
pub mut:
	html  string
	slots []SlotDesc
	// wrap is 'svg' or 'math' for a row whose root element is SVG or MathML: the
	// browser only reads `<circle>` as SVG inside an `<svg>`, so the skeleton is
	// parsed inside one
	wrap string
}

// is_child reports whether the root of the template is a child component.
pub fn (ct CompiledTemplate) is_child() bool {
	return ct.html == anchor_html
}

@[params]
pub struct CompileOpt {
pub:
	// scope_attr, when set, is put on every element of the skeleton (and of the
	// @if/@for rows), so the component's scoped CSS (css.scope) matches it
	scope_attr string
}

// compile turns a parsed template Tree into its static skeleton + slot table.
// The root is what the runtime clones and mounts, so it is one element, not conditional
// or repeated.
pub fn compile(tree ast.Tree, opt CompileOpt) !CompiledTemplate {
	root := tree.root
	if root.cond != none || root.each != none || root.is_else {
		return error('the root element <${root.tag}> of a template cannot have @if, @else or @for: wrap it in an element')
	}
	return compile_node(root, opt.scope_attr, parser.part_of(root.tag))!
}

// compile_node compiles `root` as a template of its own: the component's, or a
// row's. `ns` is the foreign content it sits in ('svg', 'math', or '' for HTML).
fn compile_node(root ast.Node, scope string, ns string) !CompiledTemplate {
	mut sl := []SlotDesc{}
	html := serialize(root, []int{}, scope, ns, mut sl)!
	return CompiledTemplate{
		html:  html
		slots: sl
		wrap:  if root.foreign && root.tag.to_lower() !in ['svg', 'math'] { ns } else { '' }
	}
}

// serialize emits the static HTML for `node` (placed at `path`, inside foreign
// content `ns`) and appends any slots it contributes to `sl`.
fn serialize(node ast.Node, path []int, scope string, ns string, mut sl []SlotDesc) !string {
	if node.kind == .component { // the root of the template, or of a row
		sl << SlotDesc{
			kind:   .child
			anchor: 0
			child:  node
		}
		return anchor_html
	}
	mut s := '<' + node.tag
	for a in node.attrs {
		s += ' ${a.name}="${a.value.replace('"', '&quot;')}"'
	}
	if scope != '' {
		s += ' ' + scope
	}
	// the node's own dynamic bindings become slots keyed to this element; @bind
	// first, so its writer runs before an @input handler on the same element
	if b := node.binding {
		sl << SlotDesc{
			kind:        .bind
			path:        path.clone()
			target_expr: b.target_expr
		}
	}
	for ev in node.events {
		sl << SlotDesc{
			kind:      .event
			path:      path.clone()
			name:      ev.name
			handler:   ev.handler_expr
			modifiers: ev.modifiers
			keys:      ev.keys
		}
	}
	for cb in node.class_bindings {
		sl << SlotDesc{
			kind: .toggle
			path: path.clone()
			name: cb.name
			expr: cb.expr
		}
	}
	for ab in node.attr_bindings {
		if ab.name.to_lower() == 'class' {
			// added through classList, so the static `class` stays; `name` lists
			// the classes it must never remove (the static ones and class:x's)
			mut owned := []string{}
			for a in node.attrs {
				if a.name.to_lower() == 'class' {
					owned << a.value.fields()
				}
			}
			owned << node.class_bindings.map(it.name)
			sl << SlotDesc{
				kind: .classes
				path: path.clone()
				name: owned.join(' ')
				expr: ab.expr
			}
			continue
		}
		// setAttribute lowercases an HTML attribute's name; SVG's keep their case
		name := if node.foreign { ab.name } else { ab.name.to_lower() }
		sl << SlotDesc{
			kind: if is_flag(node, name) {
				SlotKind.flag
			} else if !node.foreign && name == 'value' && node.tag.to_lower() in [
				'input',
				'select',
				'textarea',
			] {
				SlotKind.value
			} else {
				SlotKind.attr
			}
			path: path.clone()
			name: name
			expr: ab.expr
		}
	}

	s += '>'
	if parser.is_void(node.tag) {
		return s // void elements have no children and no closing tag
	}
	tag := node.tag.to_lower()
	// what the children sit in: <svg>/<math> start foreign content, and
	// <foreignObject>, <desc>, <mtext>… hold HTML again (as the parser tracks it)
	inner_ns := if tag in ['svg', 'math'] {
		tag
	} else if node.foreign && parser.holds_html(node) {
		''
	} else {
		ns
	}
	first_slot := sl.len
	children := node.children.filter(it.kind != .comment) // user comments don't ship
	has_interp := children.any(it.kind == .interpolation)
	only_text := children.all(it.kind in [.text, .interpolation])
	if has_interp && only_text {
		// text and interpolations only: ONE text slot sets the element's
		// textContent to their concatenation
		mut parts := []TextPart{}
		for ch in children {
			parts << TextPart{
				is_expr: ch.kind == .interpolation
				// literal text is set via textContent, which doesn't decode
				// references the way the skeleton's HTML parse does — decode
				// here (a raw-text body has none)
				text:    if ch.kind == .interpolation {
					ch.expr
				} else if node.raw_text {
					ch.text
				} else {
					parser.decode_entities(ch.text)
				}
			}
		}
		sl << SlotDesc{
			kind:  .text
			path:  path.clone()
			parts: parts
		}
	} else {
		mut ei := 0 // element-child index (text/anchors don't advance it)
		mut ai := 0 // anchor index among this element's comment children
		if !node.foreign && tag in parser.newline_elements && children.len > 0
			&& children[0].kind == .text
			&& parser.decode_entities(children[0].text).starts_with('\n') {
			// the browser drops a newline right after the start tag, as the
			// parser did; write one more, so the one the author kept survives
			s += '\n'
		}
		mut k := 0
		for k < children.len {
			child := children[k]
			k++
			if child.kind == .text {
				// a `<` that is text here could be markup to the browser
				// (`<?xml` is a bogus comment there, shifting the anchors); a
				// raw-text body is written as is
				s += if node.raw_text { child.text } else { child.text.replace('<', '&lt;') }
				continue
			}
			if child.kind == .element && child.each == none && child.cond == none
				&& !child.is_else {
				mut cp := path.clone()
				cp << ei
				s += serialize(child, cp, scope, inner_ns, mut sl)!
				ei++
				continue
			}
			// everything else leaves an anchor comment: an interpolation beside
			// elements (its own text node), @for, @if, and a child component
			if child.kind == .interpolation {
				sl << SlotDesc{
					kind:   .text
					path:   path.clone()
					anchor: ai
					parts:  [TextPart{
						is_expr: true
						text:    child.expr
					}]
				}
			} else if ea := child.each {
				// @for: the row repeats at the anchor
				sl << SlotDesc{
					kind:        .list
					path:        path.clone()
					anchor:      ai
					source_expr: ea.source_expr
					item_name:   ea.item_name
					index_name:  ea.index_name
					key_expr:    ea.key_expr
					pos:         child.pos
					row:         compile_node(strip_each(child), scope, inner_ns)!
				}
			} else if c := child.cond {
				// @if: the branch that holds renders at the anchor. Its @else-if /
				// @else siblings (past any whitespace) are the slot's other branches.
				mut elses := []ElseBranch{}
				for !child.is_else {
					mut n := k
					for n < children.len && children[n].kind == .text
						&& children[n].text.trim_space() == '' {
						n++
					}
					if n >= children.len || !children[n].is_else {
						break
					}
					e := children[n]
					k = n + 1
					elses << ElseBranch{
						cond_expr: if ec := e.cond { ec.expr } else { '' }
						row:       compile_node(strip_cond(e), scope, inner_ns)!
					}
					if e.cond == none {
						break // @else ends the chain
					}
				}
				if child.is_else {
					return error('@else-if on <${child.tag}> does not follow an @if')
				}
				sl << SlotDesc{
					kind:      .cond
					path:      path.clone()
					anchor:    ai
					cond_expr: c.expr
					row:       compile_node(strip_cond(child), scope, inner_ns)!
					elses:     elses
				}
			} else if child.is_else {
				return error('@else on <${child.tag}> does not follow an @if')
			} else {
				sl << SlotDesc{
					kind:   .child
					path:   path.clone()
					anchor: ai
					child:  child
				}
			}
			s += anchor_html
			ai++
		}
	}
	if tag == 'template' && sl.len > first_slot {
		return error('<template> cannot hold bindings: the browser parses its content into an inert fragment the runtime cannot reach')
	}

	s += '</' + node.tag + '>'
	return s
}

fn strip_each(node ast.Node) ast.Node {
	mut c := node
	c.each = none
	return c
}

fn strip_cond(node ast.Node) ast.Node {
	mut c := node
	c.cond = none
	c.is_else = false
	return c
}
