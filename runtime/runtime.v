// The Template / bind engine — the runtime the generated `view()` imports.
//
// A component compiles (phase 04) to a STATIC SKELETON plus a SLOT TABLE: the
// markup with its dynamic holes emptied, and, for each hole, where it lives
// (an element-child-index `path` from the clone root) and what it is (text /
// attribute / event / two-way / @if / @for). At runtime `view()` does:
//
//   1. instance()      — clone the skeleton into a fresh node tree;
//   2. bind_*_ctx(...)  — wire each slot to a reactive effect (vcsr.signal):
//                         reading a signal subscribes the slot, writing it
//                         re-runs ONLY that slot's patch — O(dependents), no
//                         diff, no virtual DOM;
//   3. view()           — hand back the live root.
//
// THIS FILE holds the slot table types the generated code and the runtime
// share. bind.v holds the bindings themselves (bind_*_ctx, Instance, View),
// written once over a few DOM primitives; the backend that provides those is
// selected at compile time by the `-d wasm_browser` flag:
//
//   • backend_native_notd_wasm_browser.v — default: an in-memory mock DOM, built
//     with vcsr's own parser, serialized by html() — testable without a browser.
//   • backend_wasm_d_wasm_browser.v      — `-d wasm_browser`: the real DOM via
//     host FFI, holding NO string-keyed maps and not running the V parser (both
//     of which fail on wasm — see docs/WASM-PATHS-ANALYSIS.md §2.1).
//
// So the generated `view()` compiles unchanged against either. Build with
// -enable-globals (the effect stack is global).
module runtime

import strconv

// SlotKind classifies a dynamic hole. Matches phase 02 / phase 04 exactly.
pub enum SlotKind {
	text    // an element's textContent follows an expression
	attr    // an attribute value follows an expression (`name`)
	flag    // a boolean attribute (`name`) is there while the expression is true
	value   // :value of a form field: what it shows follows an expression
	event   // a DOM event runs a handler (`name` = event, e.g. 'click')
	bind    // two-way: value follows an expression AND writes back on input
	cond    // @if: an anchor; the branch of the chain that holds renders before it
	list    // @for: an anchor; its rows, one per item, render before it (list.v)
	toggle  // class:name: class `name` is on while the expression is true
	classes // :class: the classes the expression names, beside the static ones
	child   // a child component: an anchor; its view renders before it (child.v)
}

// SlotDesc locates one hole and says what it is. Emitted as a plain const by
// codegen, so every field is pub and the shape is frozen.
pub struct SlotDesc {
pub:
	kind   SlotKind
	path   []int // element-child-index path from the clone root
	anchor int = -1 // >= 0: the slot is the anchor-th comment child of `path` (see slots.anchor_html)
	name   string // attribute name (attr, flag) or event name (event); else ''
	mods   string // event: its modifiers, e.g. `prevent stop`
	keys   string // event: the keys it is for, one per line (`Enter`); '' for any
}

// Template is a compiled template (a component's, or a row's): the static
// skeleton + the slot table, plus the component's scoped stylesheet, which
// instance() adds to the page once. `wrap` is 'svg' or 'math' for a row whose
// root is an SVG or MathML element: the skeleton is parsed inside one, since
// `<circle>` on its own is an unknown HTML element.
pub struct Template {
pub:
	html  string
	slots []SlotDesc
	css   string
	wrap  string
}

__global (
	vcsr_styles       []string // the stylesheets added so far, in order
	vcsr_live_handles int // node handles the live views hold (see live_handles)
)

// live_handles is how many DOM node handles the views alive now hold: one for
// each view's root and one for each of its slots. A handle keeps its node, and
// the tree the node is in, alive in the host, so a view that goes away must
// give all of its handles back; a test checks that here.
pub fn live_handles() int {
	return vcsr_live_handles
}

// add_style adds `css` to the page, once however many instances ask for it. A template
// brings its own; a component that is all another one has none to bring it.
pub fn add_style(css string) {
	if css != '' && css !in vcsr_styles {
		vcsr_styles << css
		dom_add_style(css)
	}
}

// class_diff lists the classes to remove (in `old`, not in `new`, and not
// `owned`: the element's static classes and class:x names, which :class must
// leave alone) and to add (in `new`, not in `old`) when a `:class` value changes.
fn class_diff(old string, new string, owned string) ([]string, []string) {
	o := old.fields()
	n := new.fields()
	keep := owned.fields()
	return o.filter(it !in n && it !in keep), n.filter(it !in o)
}

// typed is the text a form field gave, as a value of the type of `like` (what the
// signal it is bound to holds). A number the user has not finished (`-`, or nothing)
// is 0, and one the type cannot hold is the nearest it can. An enum is read by the text
// of its values or by their names, and a text that is neither leaves it as it was.
pub fn typed[T](like T, text string) T {
	$if T is string {
		return text
	} $else $if T is bool {
		return text == 'true'
	} $else $if T is f64 {
		return nearest(text.f64(), 1.7976931348623157e+308)
	} $else $if T is f32 {
		return nearest(text.f32(), f32(3.4028234663852886e+38))
	} $else $if T is $int && T !is rune {
		return whole[T](text)
	} $else $if T is $enum {
		$for value in T.values {
			if text == to_str(value.value) || text == value.name {
				return value.value
			}
		}
		return like
	} $else {
		$compile_error('@bind takes a signal of a string, a number, a bool or an enum')
	}
}

// nearest is `x`, or as near to it as a number no further from 0 than `most` can be.
fn nearest[T](x T, most T) T {
	return if x > most {
		most
	} else if x < -most {
		-most
	} else if x == x {
		x
	} else {
		T(0) // `nan`
	}
}

// whole is the whole number `text` starts with, or as near to it as type T gets.
fn whole[T](text string) T {
	digits := text.trim_left('+-')
	mut far := digits.u64() // from 0: a u64 stops at the most it can hold
	if digits.contains_any('.eE') {
		x := digits.f64()
		far = if x < 18446744073709551616.0 { u64(x) } else { u64(18446744073709551615) }
	}
	above, below := reach[T]()
	if text.starts_with('-') {
		return T(u64(0) - if far > below { below } else { far })
	}
	return T(if far > above { above } else { far })
}

// reach is how far from 0 a whole number of type T can be, above it and below. An `int` has
// 32 bits in the browser, so it has them in a native test too.
fn reach[T]() (u64, u64) {
	$if T is i8 {
		return 0x7f, 0x80
	} $else $if T is i16 {
		return 0x7fff, 0x8000
	} $else $if T is i64 {
		return 0x7fff_ffff_ffff_ffff, 0x8000_0000_0000_0000
	} $else $if T is u8 {
		return 0xff, 0
	} $else $if T is u16 {
		return 0xffff, 0
	} $else $if T is u64 {
		return 0xffff_ffff_ffff_ffff, 0
	} $else $if T is u32 || T is uint {
		return 0xffff_ffff, 0
	} $else {
		return 0x7fff_ffff, 0x8000_0000
	}
}

// already reports whether `text`, which the user is typing in a field, gives `v` as it is:
// `2.` gives 2, and so does `2.5` to a signal of an int.
fn already[T](text string, v T) bool {
	$if T is string || T is bool || (T is $int && T !is rune) || T is $float || T is $enum {
		return typed(v, text) == v
	} $else {
		return text == to_str(v)
	}
}

// in_field is `v` as a form field holds it: a whole number has no `.0`, so it is the text of
// an <option>2</option>.
fn in_field[T](v T) string {
	$if T is $float {
		return to_str(v).trim_string_right('.0')
	} $else {
		return to_str(v)
	}
}

// name_of is the name of an enum's value, which is another text for it if the enum has a
// str() of its own. For any other type it is ''.
fn name_of[T](v T) string {
	$if T is $enum {
		$for value in T.values {
			if value.value == v {
				return value.name
			}
		}
	}
	return ''
}

// to_str renders any bound value to text. Codegen wraps every text/attr/value
// expression in this, so it is a no-op on strings and correct for the scalar
// types bindings use (int/f64/bool). NOTE: a non-scalar operand (a struct/map)
// renders via V's autogenerated debug str() — a multi-line dump in the DOM. The
// intent is that bound expressions are string/numeric; richer types should be
// formatted in the component before binding (a future codegen type-check could
// enforce this).
pub fn to_str[T](v T) string {
	$if T is string {
		return v
	} $else $if T is $float {
		text := '${v}'
		if !text.contains('e') || v >= 1e+21 || v <= -1e+21 {
			return text
		}
		// V writes 1500000.0 as 1.5e+06, which is not how a page does
		$if T is f32 {
			return strconv.f32_to_str_l(v)
		} $else {
			return strconv.f64_to_str_l(v)
		}
	} $else {
		return '${v}'
	}
}
