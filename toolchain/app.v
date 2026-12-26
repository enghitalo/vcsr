module toolchain

import os
import x.json2
import vcsr.router { Route }

// App is what app.json says of an app. It is in the folder of the app, beside src/, and none
// of it is needed.
pub struct App {
pub:
	name   string            // for the title of its page; the name of the folder, if it says none
	routes []Route           // see ../router
	styles map[string]string // the CSS of a component, by its name
}

// app reads the app.json of the app in the folder `dir`, if there is one.
pub fn app(dir string) !App {
	folder := os.file_name(os.abs_path(dir))
	path := os.join_path(dir, 'app.json')
	if !os.exists(path) {
		return App{
			name: folder
		}
	}
	return read_app(os.read_file(path)!, folder) or { error('${path}: ${err.msg()}') }
}

fn read_app(text string, folder string) !App {
	root := json2.decode[json2.Any](text)!.as_map()
	mut routes := []Route{}
	if said := root['routes'] {
		routes = read_routes(said) or {
			return error('"routes" is a list of an address and the component that is its page, each like {"path": "/", "component": "Home"}')
		}
		router.check(routes)!
	}
	mut styles := map[string]string{}
	if st := root['styles'] {
		for k, v in st.as_map() {
			styles[k] = v.str()
		}
	}
	return App{
		name:   (root['name'] or { json2.Any(folder) }).str()
		routes: routes
		styles: styles
	}
}

// read_routes is none if what app.json says is not in the form that it takes.
fn read_routes(said json2.Any) ?[]Route {
	mut routes := []Route{}
	if said !is []json2.Any {
		return none
	}
	for one in said.as_array() {
		if one !is map[string]json2.Any {
			return none
		}
		m := one.as_map()
		path := m['path'] or { return none }
		name := m['component'] or { return none }
		if path !is string || name !is string {
			return none
		}
		routes << Route{
			path:      path.str()
			component: name.str()
			lazy:      (m['lazy'] or { json2.Any(false) }).bool()
		}
	}
	return routes
}
