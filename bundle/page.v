module bundle

import os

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
	markup := without_comments(html).to_lower()
	mut at := markup.index('</head>') or {
		return error('${path}: the tags that load the app go before </head>, and there is none')
	}
	if mounts && !['id="app"', "id='app'", 'id=app>', 'id=app '].any(markup.contains(it)) {
		return error('${path}: the app goes in the element with id="app", and there is none')
	}
	line := html[..at].last_index_u8(`\n`) + 1
	if html[line..at].trim_space() == '' {
		at = line // before the line, not in it
	}
	return html[..at] + tags.map('  ${it}\n').join('') + html[at..]
}

// without_comments is the page with its comments blanked out, byte for byte.
fn without_comments(html string) string {
	mut out := html.bytes()
	mut i := 0
	for {
		from := html.index_after('<!--', i) or { break }
		to := (html.index_after('-->', from + 4) or { html.len - 3 }) + 3
		for k in from .. to {
			out[k] = ` `
		}
		i = to
	}
	return out.bytestr()
}

fn escape(text string) string {
	return text.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;'])
}
