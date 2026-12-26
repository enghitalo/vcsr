// What a template may write on an element beside its attributes: events
// (`@name.modifier="handler"`) and two-way bindings (`@bind="signal"`).
module parser

import vcsr.ast

// event_modifiers change what an event does before its handler runs: `.prevent` stops
// the browser's own action, `.stop` keeps the event from the elements around this one,
// `.once` runs the handler for the first event only, and `.self` ignores the events
// that fired on an element inside this one.
const event_modifiers = ['prevent', 'stop', 'once', 'self']

// held_keys are the keys a mouse or keyboard event can ask to be held: `@click.ctrl`.
const held_keys = ['ctrl', 'shift', 'alt', 'meta']

const key_events = ['keydown', 'keyup', 'keypress']

const mouse_events = ['click', 'dblclick', 'auxclick', 'contextmenu', 'wheel', 'drop']

fn has_held_keys(event string) bool {
	return event in key_events || event in mouse_events || event.starts_with('mouse')
		|| event.starts_with('pointer') || event.starts_with('touch') || event.starts_with('drag')
}

// key_of is the KeyboardEvent.key a key event's modifier stands for (`.enter` →
// `Enter`), or '' if it is not one. A letter or a digit stands for itself.
fn key_of(name string) string {
	if name.len == 1 {
		return if name[0].is_alnum() { lower(name) } else { '' }
	}
	return match name {
		'f1', 'f2', 'f3', 'f4', 'f5', 'f6', 'f7', 'f8', 'f9', 'f10', 'f11', 'f12' {
			name.to_upper()
		}
		'enter' { 'Enter' }
		'tab' { 'Tab' }
		'esc', 'escape' { 'Escape' }
		'space' { ' ' }
		'up' { 'ArrowUp' }
		'down' { 'ArrowDown' }
		'left' { 'ArrowLeft' }
		'right' { 'ArrowRight' }
		'backspace' { 'Backspace' }
		'delete' { 'Delete' }
		'insert' { 'Insert' }
		'home' { 'Home' }
		'end' { 'End' }
		'page-up' { 'PageUp' }
		'page-down' { 'PageDown' }
		else { '' }
	}
}

// read_event reads the event attribute at `pos` of <tag>: `attr` is its name without
// the `@` (`keydown.enter.prevent`), `handler` its value.
fn (p &Parser) read_event(tag string, attr string, handler string, pos int) !ast.EventBinding {
	parts := attr.split('.')
	name := parts[0]
	if name in ['elseif', 'else_if', 'elif'] {
		return error('@${name} on <${tag}> at ${p.at(pos)}: write @else-if="…"')
	}
	if name in ['bind', 'if', 'else-if', 'else', 'for'] {
		return error('@${attr} on <${tag}> at ${p.at(pos)}: @${name} takes no modifiers')
	}
	if parts.len > 1 && is_component_name(tag) {
		return error('@${attr} on <${tag}> at ${p.at(pos)}: modifiers are for the events of the browser, and <${tag}> is a component')
	}
	mut modifiers := []string{}
	mut keys := []string{}
	for m in parts[1..] {
		if m in event_modifiers || (m in held_keys && has_held_keys(name)) {
			modifiers << m
		} else if m != '' && name in key_events && key_of(m) != '' {
			keys << key_of(m)
		} else {
			mut known := '.prevent, .stop, .once and .self'
			if has_held_keys(name) {
				known += ', .ctrl, .shift, .alt and .meta'
			}
			if name in key_events {
				known += ', and keys such as .enter, .esc, .up, .f1 or .a'
			}
			return error('@${attr} on <${tag}> at ${p.at(pos)}: unknown modifier .${m} (@${name} takes ${known})')
		}
	}
	if name == '' {
		return error('@="${handler}" on <${tag}> at ${p.at(pos)} does not say which event it is for, e.g. @click="${handler}"')
	}
	// `@submit.prevent` alone is worth something
	if handler.trim_space() == '' && 'prevent' !in modifiers && 'stop' !in modifiers {
		return error('event @${attr} on <${tag}> needs a handler, e.g. @${attr}="method", at ${p.at(pos)}')
	}
	return ast.EventBinding{
		name:         name
		modifiers:    modifiers
		keys:         keys
		handler_expr: handler.trim_space()
	}
}

// check_field refuses what no field could do: a @bind on an element without a value, or
// with one that a signal cannot hold, and a value for a file field.
fn (p &Parser) check_field(node ast.Node, open int) ! {
	tag := lower(node.tag)
	typ := lower(static_attr(node, 'type'))
	if tag == 'input' && typ == 'file' {
		for name in node.attr_bindings.map(it.name).filter(lower(it) == 'value') {
			return error(':${name} on <${node.tag}> at ${p.at(open)}: only the user can choose a file')
		}
	}
	if node.binding == none {
		return
	}
	at := '@bind on <${node.tag}> at ${p.at(open)}'
	if tag !in ['input', 'select', 'textarea'] && !tag.contains('-') {
		return error('${at}: it goes on a form field (<input>, <select>, <textarea>)')
	}
	if tag == 'input' && typ == 'file' {
		return error('${at}: only the user can choose a file; read it in a @change handler')
	}
	if tag == 'input' && typ in ['button', 'submit', 'reset', 'image'] {
		return error('${at}: a button has no value for the user to change')
	}
	if tag == 'select' && (node.attrs.any(lower(it.name) == 'multiple')
		|| node.attr_bindings.any(lower(it.name) == 'multiple')) {
		return error('${at}: a <select multiple> has several values; use :selected on its options and a @change handler')
	}
}

// static_attr is the value of a static attribute of `node`, or ''.
fn static_attr(node ast.Node, name string) string {
	for a in node.attrs {
		if lower(a.name) == name {
			return a.value
		}
	}
	return ''
}
