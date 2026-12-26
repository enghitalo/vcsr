// The pages of an app. vcsr writes a component, `Routes`, from the routes of app.json, which
// shows the one that takes the address of the page (see ../router):
//
//	<nav><a href="/">Recipes</a> <a href="/about">About</a></nav>
//	<Routes />
//
// It is a component like any other: a page is the branch of an @if, and what the address says
// for `:id` is a prop, `id`, of the page that the route shows.
module component

import vcsr.router { Route }

// routes_name is the component that vcsr writes.
pub const routes_name = 'Routes'

// routes_logic is what a template sees of `Routes`.
pub fn routes_logic(table []Route) !Logic {
	return read_logic(routes_source(table))
}

// routes is the component `Routes`, for an app whose components are `known`, by name.
pub fn routes(table []Route, known map[string]Logic) !Component {
	mut html := '<div style="display: contents">'
	for i, r in table {
		page := known[r.component] or {
			return error('the route ${r.path} shows ${r.component}, and there is no component with that name')
		}
		mut tag := '<${r.component} ${if i == 0 { '@if' } else { '@else-if' }}="shown() == ${i}"'
		names := router.params(r.path)
		for name in names {
			if name == 'key' {
				return error('the route ${r.path}: in a template :key is for @for, so call the parameter something else')
			}
			f := page.field(name) or {
				return error('the route ${r.path} gives `${name}` to ${r.component}, which has no field with that name')
			}
			if f.kind != .prop || f.typ != 'string' {
				return error('the route ${r.path} gives `${name}` to ${r.component}, and it changes with the address: make it a vcsr.Prop[string]')
			}
			tag += ' :${name}="param(${i}, \'${name}\')"'
		}
		needs := page.fields.filter(it.required && it.name !in names).map('`${it.name}`')
		if needs.len > 0 {
			return error('the route ${r.path} shows ${r.component}, and nothing gives it ${needs.join(', ')}')
		}
		html += tag + ' />'
	}
	made := analyze(v: routes_source(table), html: html + '</div>', components: known)!
	return Component{
		...made
		source: struct_of_routes(table)
	}
}

// struct_of_routes is what the user would write of the component: here too, with the routes in
// a constant, which V makes as the program starts. The app knows its pages then, though the
// place where they go may come later, as after a login.
fn struct_of_routes(table []Route) string {
	paths := table.map("'${esc(it.path)}'").join(', ')
	return "// The routes of app.json.
const __routes = router.pages([${paths}])

struct ${routes_name} {}

fn (r &${routes_name}) shown() int {
	return __routes.shown()
}

fn (r &${routes_name}) param(at int, name string) string {
	return __routes.param(at, name)
}
"
}

fn routes_source(table []Route) string {
	marked := struct_of_routes(table).replace('struct ', '@[vcsr.Component]\nstruct ')
	return 'module main\n\nimport vcsr\n\n${marked}'
}
