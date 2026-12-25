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
	text := os.read_file(path)!
	root := json2.decode[json2.Any](text) or { return error('${path}: ${err.msg()}') }.as_map()
	mut routes := []Route{}
	if rs := root['routes'] {
		for r in rs.as_array() {
			m := r.as_map()
			routes << Route{
				path:      (m['path'] or { json2.Any('') }).str()
				component: (m['component'] or { json2.Any('') }).str()
				lazy:      (m['lazy'] or { json2.Any(false) }).bool()
			}
		}
	}
	router.check(routes) or { return error('${path}: ${err.msg()}') }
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
