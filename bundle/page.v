module bundle

import os
import vcsr.parser

// default_page is the page of an app that has none of its own.
const default_page = '<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <link rel="icon" href="data:,">
  <title>TITLE</title>
</head>
<body>
  <div id="app"></div>
</body>
</html>
'

// page is the index.html of the bundle: that of the app, `<dir>/index.html`, or the default
// one, with the `tags` that load the app at the end of its <head>. vcsr puts the app in the
// element with id="app" (`mounts`), unless the app does that itself.
fn page(dir string, title string, tags []string, mounts bool) !string {
	path := os.join_path(dir, 'index.html')
	html := if os.exists(path) {
		os.read_file(path)!
	} else {
		default_page.replace('TITLE', escape(title))
	}
	found := parser.tags(html)
	head := found.filter(it.name == '/head')[0] or {
		return error('${path}: the tags that load the app go before </head>, and there is none')
	}
	if mounts && !found.any(it.attr('id') == 'app') {
		return error('${path}: the app goes in the element with id="app", and there is none')
	}
	mut at := head.pos
	line := html[..at].last_index_u8(`\n`) + 1
	if html[line..at].trim_space() == '' {
		at = line // before the line, not in it
	}
	return html[..at] + tags.map('  ${it}\n').join('') + html[at..]
}

fn escape(text string) string {
	return text.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;'])
}
