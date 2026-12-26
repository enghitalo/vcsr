// Phase 21 — The routes of an app (router/, component/routes.v, toolchain/app.v).
//
// app.json says which component an address shows, and vcsr makes one of them, `Routes`, that
// goes where the page does. Here: which route takes an address, the routes that can't work,
// and what is made of them. What a user does with the links of an app is in
// testdata/route-edges, on the mock and in Chrome.
//
//   v -enable-globals test tests/phase_21_routes_test.v
module main

import os
import vcsr
import vcsr.component
import vcsr.router { Route }
import vcsr.toolchain

const apps = os.join_path(os.temp_dir(), 'vcsr_phase_21_${os.getpid()}')

fn testsuite_end() {
	os.rmdir_all(apps) or {}
}

// --- the route of an address --------------------------------------------------

fn test_the_first_route_that_takes_an_address_has_it() {
	mut p := router.pages(['/', '/items', '/items/new', '/items/:id', '/items/:id/edit',
		'/:left/and/:right', '/docs/*', '/café/:dish', '/p%C3%A3o'])
	for address, want in {
		'/':                      '0'
		'/items':                 '1'
		'/items/':                '1'
		'/items?sort=name':       '1'
		'/items/new':             '2'
		'/items/7':               '3 id=7'
		'/items/new2':            '3 id=new2'
		'/items/7/edit/':         '4 id=7'
		'/salt/and/pepper':       '5 left=salt right=pepper'
		'/items/and/more':        '5 left=items right=more'
		'/docs':                  '6'
		'/docs/a/b/c':            '6'
		'/docs/and/b':            '5 left=docs right=b'
		'/caf%C3%A9/p%C3%A3o':    '7 dish=pão'
		'/caf%c3%a9/a%2Fb%20c+d': '7 dish=a/b c+d'
		'/café/100%':             '7 dish=100%'
		'/items/%zz%4':           '3 id=%zz%4'
		'/pão':                   '8'
	} {
		router.visit(address)
		at := p.shown()
		mut got := at.str()
		for name in ['id', 'left', 'right', 'dish'] {
			if name in router.params(['/', '/items', '/items/new', '/items/:id', '/items/:id/edit',
				'/:left/and/:right', '/docs/*', '/café/:dish', '/p%C3%A3o'][at]) {
				got += ' ${name}=${p.param(at, name)}'
			}
		}
		assert got == want, address
	}
	router.visit('/items/7')
	for address in ['/item', '/items//', '/items//edit', '/items/7/8', '/Items', '/x/and/', '/cafe/x'] {
		router.visit(address)
		assert router.left_for() == address && p.shown() == 3, address
	}
}

fn test_a_page_that_is_not_shown_keeps_what_its_address_said() {
	mut p := router.pages(['/', '/a/:x', '/b/:x'])
	router.visit('/a/1')
	assert p.shown() == 1 && p.param(1, 'x') == '1'
	router.visit('/b/2')
	assert p.param(2, 'x') == '2' && p.param(1, 'x') == '1'
	router.visit('/a/3')
	assert p.param(1, 'x') == '3' && p.param(2, 'x') == '2'
}

fn test_the_path_and_the_query_of_an_address() {
	router.pages(['/*'])
	router.visit('/a%20b/c/?q=x+y%2Bz&empty=&flag&q=second&flag=2&a%5Bb%5D=%C3%A9&c+d=/../e')
	assert router.path() == '/a b/c'
	assert router.query('q') == 'x y+z' // the first one
	assert router.query('a[b]') == 'é' && router.query('c d') == '/../e'
	assert router.query('empty') == '' && router.query('flag') == '' && router.query('none') == ''
	router.visit('/')
	assert router.path() == '/' && router.query('q') == ''
}

@[heap]
struct Seen {
mut:
	paths   []string
	queries []string
	items   []string
}

fn test_what_reads_a_part_of_the_address_follows_that_part() {
	p := router.pages(['/items/:id', '/*'])
	router.visit('/items/1?q=1')
	mut seen := &Seen{}
	vcsr.effect(fn [mut seen] () {
		seen.paths << router.path()
	})
	vcsr.effect(fn [mut seen] () {
		seen.queries << router.query('q')
	})
	vcsr.effect(fn [mut seen, p] () {
		seen.items << '${p.shown()} ${p.param(0, 'id')}'
	})
	router.visit('/items/1?q=1') // the same: nothing to do
	router.visit('/items/1/?q=2') // the same path
	router.visit('/items/1?r&q=2')
	router.visit('/b?q=2')
	router.visit('/items/1') // where it was before
	router.back()
	router.visit('/items/2')
	assert seen.paths == ['/items/1', '/b', '/items/1', '/b', '/items/2']
	assert seen.queries == ['1', '2', '', '2', '']
	assert seen.items == ['0 1', '1 1', '0 1', '1 1', '0 2']
}

fn test_an_address_can_have_any_text() {
	// with a dot, a server would take it for a file
	assert router.encode('aZ09-._~') == 'aZ09-%2E_~'
	assert router.encode('pão & 1/2+1=?#%\n') == 'p%C3%A3o%20%26%201%2F2%2B1%3D%3F%23%25%0A'
	mut p := router.pages(['/', '/find/:what'])
	for text in ['pão & 1/2+1=?#%', '...', 'v1.2', '%41', ' '] {
		router.visit('/find/${router.encode(text)}?q=${router.encode(text)}&r')
		assert p.shown() == 1 && p.param(1, 'what') == text && router.query('q') == text, text
	}
}

// --- where a visit leads --------------------------------------------------------

fn test_an_address_can_be_relative_to_the_one_there_is() {
	router.pages(['/*'])
	for url, want in {
		'/a/b/c':       '/a/b/c'
		'd':            '/a/b/d'
		'./e/f':        '/a/b/e/f'
		'../g':         '/a/b/g'
		'../../../../': '/'
		'h?q=1#there':  '/h'
		'?q=2':         '/h'
		'x/..':         '/'
	} {
		router.visit(url)
		assert router.path() == want, url
	}
	router.visit('/a/b/c?q=1#there')
	assert router.query('q') == '1' // the place in the page is no part of it
	router.visit('..') // `/a/`, and not `/a`
	router.visit('d')
	assert router.path() == '/a/d'
}

fn test_an_address_that_is_not_on_this_site_is_for_the_browser() {
	router.pages(['/*'])
	router.open('/a')
	for url in ['https://example.org/a', 'HTTPS:example.org', '//example.org', '/\\example.org/a',
		'https://ana@example.org:8080/a', 'http://[::1]:80/a', 'mailto:a@b.c', 'tel:+55', 'x-y.z+1:a'] {
		router.visit(url)
		assert router.left_for() == url && router.path() == '/a', url
		router.open('/a')
		router.follow(url)
		assert router.left_for() == url && router.path() == '/a', url
		router.open('/a')
	}
	for url in ['1:2', ':a', 'a/b:c', './a:b'] { // has a `:`, and is a path
		router.visit(url)
		assert router.left_for() == '' && router.path().contains(':'), url
	}
}

fn test_a_text_that_is_no_address_leads_nowhere() {
	router.pages(['/*'])
	router.open('/a')
	for url in ['//', 'https://', 'https://[', 'https://[::1', 'http://:80', '//a:b', 'https://a:99999/',
		'javascript:alert(1)', ' JavaScript:alert(1)', 'java\nscript:alert(1)'] {
		router.visit(url)
		assert router.left_for() == '' && router.path() == '/a', url
	}
	router.follow('https://[') // a link does: to an empty page
	assert router.left_for() == 'https://['
}

fn test_a_page_can_be_opened_at_an_address() {
	router.pages(['/', '/a'])
	router.visit('/a')
	router.visit('/nope')
	router.open('/a?q=1#there')
	assert router.path() == '/a' && router.query('q') == '1' && router.left_for() == ''
	router.back() // there is nothing before it
	assert router.path() == '/a'
}

fn test_the_browser_goes_back_when_the_page_is_done() {
	router.pages(['/*'])
	router.open('/a')
	router.visit('/b')
	router.visit('/c')
	router.busy(true)
	router.back()
	router.back()
	router.visit('/d')
	assert router.path() == '/d'
	router.busy(false)
	assert router.path() == '/a'
	router.busy(false)
	assert router.path() == '/a'
}

fn test_the_history_of_the_page() {
	router.pages(['/', '/a', '/b', '/c'])
	router.open('/')
	router.visit('/a')
	router.visit('/b')
	router.visit('/b') // where it is already
	router.visit('?x=1', replace: true)
	router.back()
	assert router.path() == '/a'
	router.forward()
	assert router.path() == '/b' && router.query('x') == '1'
	router.back()
	router.visit('/c') // from here on there is another way
	router.forward()
	assert router.path() == '/c'
	router.back()
	assert router.path() == '/a'
	for _ in 0 .. 200 { // to the first address, and no further
		router.back()
	}
	assert router.path() == '/'
	router.forward()
	assert router.path() != '/'
}

// --- routes that can't work -------------------------------------------------------

fn check_error(paths ...string) string {
	router.check(paths.map(Route{ path: it, component: 'Page' })) or { return err.msg() }
	return ''
}

fn test_a_route_that_can_not_work_is_an_error() {
	assert check_error() == ''
	assert check_error('/', '/a/', '/a/a/:x/a', '/:x/:y', '/a/b/c/*', '/*') == ''
	assert check_error('/', 'about') == 'the route "about" does not start with /'
	assert check_error('') == 'the route "" does not start with /'
	for path in ['/a//b', '//a', '/a//'] {
		assert check_error(path) == 'the route ${path} has nothing between two /'
	}
	assert check_error('/a?b=c') == 'the route /a?b=c is a path: what comes after ? is for router.query()'
	assert check_error('/a#b') == 'the route /a#b is a path: what comes after ? is for router.query()'
	for path in ['/*/a', '/a*', '/a/*b'] {
		assert check_error(path) == 'the route ${path}: * stands alone, at the end'
	}
	for path in ['/a/:', '/:x/:x'] {
		assert check_error(path) == 'the route ${path}: each parameter has a name of its own'
	}
	for path, part in {
		'/a/../b': '..'
		'/a/.':    '.'
		'/%2e%2E': '..'
	} {
		assert check_error(path) == 'the route ${path}: the browser takes a `${part}` out of an address'
	}
	assert check_error('/%2A', '/%3Ax', '/a%2Fb/...') == '' // texts: `*`, `:x` and `a/b`
	router.check([Route{ path: '/a' }]) or {
		assert err.msg() == 'the route /a has no component'
		return
	}
	assert false
}

fn test_a_route_that_never_has_its_turn_is_an_error() {
	never := 'never has its turn'
	for before, after in {
		'/a':         '/a/'
		'/:x':        '/a'
		'/:x/b':      '/:y/b'
		'/*':         '/'
		'/a/*':       '/a/:x/b'
		'/a/:x/:y/*': '/a/b/c/d/*'
		'/a/:x/b/:y': '/a/c/b/d'
		'/café':      '/caf%C3%A9'
		'/a%20b':     '/a b'
	} {
		assert check_error('/one/more', before, after) == 'the route ${after} ${never}: ${before} is before it, and takes the same addresses'
	}
	for before, after in {
		'/a':        '/:x'
		'/:x':       '/*'
		'/:x/*':     '/*'
		'/a/:x/*':   '/a/*'
		'/a/b':      '/a/b/c'
		'/:x/b':     '/a/:y'
		'/a/b/c':    '/a/b'
		'/a/:x/b/*': '/a/:x/*'
		'/%2A':      '/a'
		'/:y':       '/a%2Fb/c'
	} {
		assert check_error(before, after) == '', '${before} ${after}'
	}
}

// --- what is made of them ------------------------------------------------------------

// app writes an app of these components, `struct body` by name, each with the template that
// goes after a `|`, and its routes, and returns its src/.
fn app(name string, components map[string]string, routes map[string]string) string {
	src := os.join_path(apps, name, 'src')
	os.mkdir_all(src) or { panic(err) }
	for comp, said in components {
		fields, html := said.split_once('|') or { '', said }
		os.write_file('${src}/${comp.to_lower()}.v', 'module main\n\nimport vcsr\n\n@[vcsr.Component]\nstruct ${comp} {\n${fields}\n}\n') or {
			panic(err)
		}
		os.write_file('${src}/${comp.to_lower()}.html', html) or { panic(err) }
	}
	mut all := []string{}
	for path, comp in routes {
		all << '{"path": "${path}", "component": "${comp}"}'
	}
	os.write_file('${src}/../app.json', '{"routes": [${all.join(', ')}]}') or { panic(err) }
	return src
}

fn generate_error(src string) string {
	toolchain.generate(src) or { return err.msg() }
	return ''
}

fn root_of(src string) string {
	comps := toolchain.generate(src) or { return err.msg() }
	root := component.root(comps, '') or { return err.msg() }
	return root.name
}

const page = '<h1>page</h1>'

fn test_the_pages_are_a_component_that_vcsr_writes() {
	src := app('made', {
		'Home': page
		'Item': 'id vcsr.Prop[string]|<h1>{{ id }}</h1>'
	}, {
		'/':          'Home'
		'/items/:id': 'Item'
	})
	assert root_of(src) == 'Routes'
	made := os.read_file('${src}/routes.gen.v')!
	assert made.contains("const __routes = router.pages(['/', '/items/:id'])\n")
	assert made.contains("return r.param(1, 'id')")
	assert !toolchain.app(os.dir(src))!.routes[0].lazy
	// with no routes any more, it goes
	os.rm('${src}/../app.json')!
	toolchain.generate(src)!
	assert !os.exists('${src}/routes.gen.v') && os.exists('${src}/home.gen.v')
	assert toolchain.app(os.dir(src))!.routes.len == 0
}

fn test_the_page_starts_with_what_is_around_the_routes() {
	routes := {
		'/':  'One'
		'/*': 'Two'
	}
	two := {
		'One': page
		'Two': page
	}
	assert root_of(app('alone', two, routes)) == 'Routes'
	mut around := two.clone()
	around['Shell'] = '<main><Routes /></main>'
	around['Spare'] = page // nobody uses it
	assert root_of(app('shell', around, routes)) == 'Shell'
	around['Outer'] = '<div><Shell /></div>'
	assert root_of(app('outer', around, routes)) == 'Outer'
	around['App'] = '<div><Shell @if="true" /></div>'
	assert root_of(app('app', around, routes)) == 'App'
	around['App'] = page
	assert root_of(app('forgot', around, routes)) == 'App has no place for the pages of app.json: put <Routes /> where they go'
	around.delete('App')
	around['Other'] = '<Routes />'
	assert root_of(app('two', around, routes)) == 'which component does the page start with? Here no other uses Other, Outer. Call it App'
}

fn test_one_page_needs_no_routes_but_can_have_something_around_it() {
	one := app('one', {
		'Home':  page
		'Other': page
	}, {
		'/': 'Home'
	})
	toolchain.generate(one)!
	assert !os.exists('${one}/routes.gen.v')
	shell := app('one-shell', {
		'Home': page
		'App':  '<main><Routes /></main>'
	}, {
		'/': 'Home'
	})
	assert root_of(shell) == 'App' && os.exists('${shell}/routes.gen.v')
	assert root_of(app('one-other', {
		'Home': page
	}, {
		'/home': 'Home'
	})) == 'Routes'
}

fn test_what_a_route_gives_is_a_prop_of_its_page() {
	mut said := map[string]string{}
	for name, fields in {
		'missing':  'name vcsr.Prop[string]'
		'plain':    'id string'
		'number':   'id vcsr.Prop[int]'
		'required': 'id vcsr.Prop[string]\n\tname string @[required]\n\tn &vcsr.Signal[int]'
		'given':    'id vcsr.Prop[string] @[required]'
	} {
		src := app('gives-${name}', {
			'Home': page
			'Item': '${fields}|${page}'
		}, {
			'/':          'Home'
			'/items/:id': 'Item'
		})
		said[name] = generate_error(src).replace(src, 'src')
	}
	assert said['missing'] == 'src: the route /items/:id gives `id` to Item, which has no field with that name'
	assert said['plain'] == 'src: the route /items/:id gives `id` to Item, and it changes with the address: make it a vcsr.Prop[string]'
	assert said['number'] == said['plain']
	assert said['required'] == 'src: the route /items/:id shows Item, and nothing gives it `name`, `n`'
	assert said['given'] == ''
	key := app('gives-key', {
		'Home': 'key vcsr.Prop[string]|${page}'
	}, {
		'/p/:key': 'Home'
	})
	assert generate_error(key) == '${key}: the route /p/:key: in a template :key is for @for, so call the parameter something else'
}

fn test_routes_and_components_that_do_not_go_together() {
	home := {
		'Home': page
	}
	src := app('no-page', home, {
		'/':  'Home'
		'/*': 'Lost'
	})
	assert generate_error(src) == '${src}: the route /* shows Lost, and there is no component with that name'
	bad := app('bad', home, {
		'/': 'Home'
		'a': 'Home'
	})
	assert generate_error(bad).ends_with('/app.json: the route "a" does not start with /')
	for said in ['{}', '"/"', '["/"]', 'null', '[{"path": "/"}]', '[{"component": "Home"}]',
		'[{"path": 1, "component": "Home"}]', '[{"path": "/", "component": null}]'] {
		os.write_file('${bad}/../app.json', '{"routes": ${said}}')!
		assert generate_error(bad).ends_with('/app.json: "routes" is a list of an address and the component that is its page, each like {"path": "/", "component": "Home"}'), said
	}
	os.write_file('${bad}/../app.json', '{"routes": []}')!
	assert generate_error(bad) == ''
	taken := app('taken', {
		'Home':   page
		'Routes': page
	}, {
		'/': 'Home'
	})
	assert generate_error(taken) == '${taken}/routes.v: vcsr makes a component Routes of the routes in app.json, so this one needs another name'
	none_ := app('none', {
		'Home': '<main><Routes /></main>'
	}, {})
	assert generate_error(none_).contains('there is no component Routes beside Home: it comes from the routes in app.json')
	other := app('other', {
		'Home': '<main><Other /></main>'
	}, {})
	assert generate_error(other).contains('there is no component Other beside Home (')
	// one of the user with that name is fine while app.json has no routes
	assert root_of(app('own', {
		'Routes': page
		'App':    '<main><Routes /></main>'
	}, {})) == 'App'
	itself := app('itself', home, {
		'/':  'Home'
		'/a': 'Routes'
	})
	assert generate_error(itself) == '${itself}: the route /a shows Routes, and there is no component with that name'
	within := app('within', {
		'Home': '<main><Routes /></main>'
	}, {
		'/':  'Home'
		'/a': 'Home'
	})
	assert generate_error(within).contains('<Home> holds <Routes> holds <Home>, and so on without end: a page of the routes cannot have <Routes /> in it')
	told := app('told', {
		'Home': page
		'App':  '<Routes class="wide" />'
	}, {
		'/':  'Home'
		'/a': 'Home'
	})
	assert generate_error(told).contains('<Routes> has no `class` (component App, line 1')
}

fn test_a_path_can_have_a_quote() {
	src := app('quote', {
		'Home': page
	}, {
		'/':     'Home'
		"/it's": 'Home'
	})
	toolchain.generate(src)!
	assert os.read_file('${src}/routes.gen.v')!.contains("router.pages(['/', '/it\\'s'])")
}
