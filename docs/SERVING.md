# Serving what vcsr built

`vcsr build` writes files, and the server has nothing to do but send them. `vcsr serve <app>`
does, with [vanilla](https://github.com/enghitalo/vanilla); this is what is in there, and how to
have a server of your own.

## The files

```
dist/
├── index.html              the page: yours, or one with a <div id="app">; it loads app.js
├── app.[hash].js           the browser side of the module (runtime/vcsr_host.js), which starts it
├── core.[hash].wasm        the app: V's runtime, vcsr's, and the components with their styles
├── app.[hash].css          the styles of the whole page (src/styles.css), if it has any
├── *.br / *.gz             the same files, compressed (with --release)
└── manifest.json           what each of them is, for a program that deploys them
```

A name with a hash is of those bytes alone. `index.html` has none, and names the others: a new
build is there as soon as that one is.

## With vanilla

Its `static_assets` reads the folder once, as the program starts, and has the answer for each
file ready:

```v
import enghitalo.vanilla.core
import enghitalo.vanilla.http1_1.response
import enghitalo.vanilla.static_assets

const assets = static_assets.new(static_assets.Config{
	root: 'dist'
}) or { panic(err) }

fn handle(req []u8, mut out []u8, _client_fd int, _worker_state voidptr, mut _event_loop core.EventLoop) core.Step {
	assets.respond_into(req, mut out) or {
		out << response.tiny_bad_request_response
		return .close
	}
	return .done
}
```

What the server has of its own to answer goes before that call.
[examples/serve-with-vanilla](../examples/serve-with-vanilla) is a whole program.

## With another server

It has to do what `static_assets` does for these files:

| | why |
|---|---|
| `core.[hash].wasm` is `Content-Type: application/wasm` | or the browser does not compile it as it arrives |
| the `.br` or `.gz` beside a file for a browser that takes it, with `Content-Encoding` and `Vary: Accept-Encoding` | a third of the bytes |
| `Cache-Control: public, max-age=31536000, immutable` for a name with a hash, `no-cache` for `index.html` | so that a new build shows at once, and nothing else is asked for twice |
| `index.html` for an address that is no file, like `/recipes/7` | the pages of an app are in its module |
| a 404 for a file that is not there, like `/core.00000000.wasm` | a page in place of a module is an error that is hard to read |

`manifest.json` is for the program that puts them there. It has the type of each file, whether
its name has a hash (`immutable`), its `integrity` and the routes of the app.
[Phase 09](../tests/phase_09_vanilla_manifest_test.v) builds a bundle, asks `static_assets` for
each file, and compares the answer with the manifest.
