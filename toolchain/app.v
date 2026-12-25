module toolchain

import os
import x.json2
import vcsr.router { Route }

// App is what app.json says of an app. It is in the folder of the app, beside src/, and none
// of it is needed.
pub struct App {
pub:
	name   string  // for the title of its page; the name of the folder, if it says none
	routes []Route // see ../router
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
	only(root.keys(), ['name', 'routes'])!
	mut routes := []Route{}
	if rs := root['routes'] {
		for r in rs.as_array() {
			m := r.as_map()
			only(m.keys(), ['path', 'component'])!
			routes << Route{
				path:      (m['path'] or { json2.Any('') }).str()
				component: (m['component'] or { json2.Any('') }).str()
			}
		}
	}
	router.check(routes)!
	return App{
		name:   (root['name'] or { json2.Any(folder) }).str()
		routes: routes
	}
}

// only is an error if one of the words is not known: nothing would read what it says.
fn only(words []string, known []string) ! {
	for word in words {
		if word !in known {
			return error('"${word}" says nothing here, only ${known.join(' and ')} do')
		}
	}
}
