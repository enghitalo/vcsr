// Phase 08 — Bundle emission: dist/ + hashing + brotli.
//
// GOAL: write the servable bundle. An index.html with nothing in it but the element that the
// app goes in, which loads the hashed app.js; content-hashed filenames for every cacheable
// asset; precompressed (.br/.gz) siblings for text/wasm; and the single app.css. This is what
// vanilla will serve. The app is one that comes with its module compiled: phase 20 compiles.
module main

import vcsr.bundle { Bundle }

fn built() Bundle {
	return bundle.build('testdata/fixture-app', release: true) or { panic(err) }
}

fn test_the_page_has_only_where_the_app_goes() {
	b := built()
	html := b.text('index.html')!
	assert html.contains('<body>\n  <div id="app"></div>\n</body>')
	assert html.contains('<script type="module" src="/${b.find('app.*.js')!.name}"></script>')
	assert html.contains('<link rel="stylesheet" href="/${b.find('app.*.css')!.name}">')
}

fn test_assets_are_content_hashed() {
	b := built()
	// e.g. core.9f3a1c.wasm — the hash is part of the name
	assert b.find('core.*.wasm')!.name.split('.').len == 3
	assert b.find('app.*.css')!.name != ''
	assert b.find('app.*.js')!.name != ''
}

fn test_index_html_is_not_hashed() {
	b := built()
	// the entrypoint keeps a stable name so deploys flip atomically
	assert b.has('index.html')
}

fn test_precompressed_siblings_exist() {
	b := built()
	js := b.find('app.*.js')!
	assert b.has(js.name + '.br')
	assert b.has(js.name + '.gz')
	wasm := b.find('core.*.wasm')!
	assert b.has(wasm.name + '.br') // wasm compresses very well
}

fn test_lazy_routes_become_separate_wasm_files() {
	b := built()
	// fixture has a lazy /reports route
	assert b.find('route-reports.*.wasm')!.name != ''
}

fn test_brotli_is_smaller_than_raw() {
	b := built()
	wasm := b.find('core.*.wasm')!
	raw := b.bytes(wasm.name)!.len
	br := b.bytes(wasm.name + '.br')!.len
	assert br < raw
}
