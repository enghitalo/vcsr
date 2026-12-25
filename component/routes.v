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
		mut tag := '<${r.component} ${if i == 0 { '@if' } else { '@else-if' }}="pages.shown() == ${i}"'
		names := router.params(r.path)
		for name in names {
			f := page.field(name) or {
				return error('the route ${r.path} gives `${name}` to ${r.component}, which has no field with that name')
			}
			if f.kind != .prop || f.typ != 'string' {
				return error('the route ${r.path} gives `${name}` to ${r.component}, and it changes with the address: make it a vcsr.Prop[string]')
			}
			tag += ' :${name}="pages.param(${i}, \'${name}\')"'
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

fn struct_of_routes(table []Route) string {
	paths := table.map("'${esc(it.path)}'").join(', ')
	return '// The routes of app.json.\nstruct ${routes_name} {\nmut:\n\tpages &router.Pages = router.pages([${paths}])\n}\n'
}

fn routes_source(table []Route) string {
	return 'module main\n\nimport vcsr\nimport vcsr.router\n\n@[vcsr.Component]\n${struct_of_routes(table)}'
}
