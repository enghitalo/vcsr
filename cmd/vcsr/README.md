# vcsr CLI

The command-line front door to the compiler, whose parts are libraries: this binary wires
them into the commands below.

## Build & install

`vcsr` imports `vcsr.*` and (for `serve`) `enghitalo.vanilla.server`/`.static_assets`,
so both the `vcsr` and `vanilla` modules must be on V's module path:

```sh
ln -s "$PWD" ~/.vmodules/vcsr               # import vcsr.*
v install enghitalo.vanilla                 # for `serve` (vanilla.server)

make install        # build + install to ~/.local/bin/vcsr (override PREFIX=)
make build          # just build in place → cmd/vcsr/vcsr
```

Once installed, keep it current straight from the CLI:

```sh
vcsr update         # git pull --ff-only origin, then rebuild + reinstall this binary
vcsr update --rebuild   # skip git; just rebuild + reinstall the current source
```

(`make update` does the same as `vcsr update`.) `vcsr update` replaces the running
binary atomically (build to a temp, then rename), so it's safe to run in place.

## Commands

```
vcsr build  <app> [--release]   compile the components in <app>/src → <app>/dist
vcsr serve  <app> [--port N]    serve <app>/dist (or a dist/) with the vanilla HTTP server
vcsr gen    <src|component>     only write the V of the components: <name>.gen.v
vcsr wasm   <src> [--out DIR]   only core.wasm + vcsr_host.js, for a page of your own
vcsr update [--rebuild]         git pull + rebuild + reinstall this binary
vcsr version | help
```

### `build` — a folder of components → a page

```sh
vcsr build examples/counter
# ✓ examples/counter → examples/counter/dist, which starts with Counter
```

It writes the V of each component in `<app>/src` (as `gen` does), and that of the entry, has
V and the clang of a [wasi-sdk](https://github.com/WebAssembly/wasi-sdk/releases) compile
them (`/opt/wasi-sdk`, or where `WASI_SDK` says), and makes the page around the module.

An app is no more than its components. What vcsr finds out by itself can be said instead:

| | by itself | to say it |
|---|---|---|
| what the page starts with | the component that no other uses, or the one called `App` | `app.json`: `{"routes": [{"path": "/", "component": "Home"}]}`, or export a `boot` of your own (as [styling](../../examples/styling) does) |
| pages for more addresses | none: `/` is all there is | `app.json`: a route for each, and `<Routes />` in the component around them (see [router](../../examples/router)) |
| the page | one with a `<div id="app">` | `<app>/index.html`: vcsr adds the tags that load the app at the end of its `<head>` |
| its title | the name of the folder | `app.json`: `{"name": "My app"}`, for the default page |
| styles for the whole page | none, only those of the components | `src/styles.css` |

The rest of the V in `src/`, in modules of its own too, is compiled with the components, and
so is the C that it names (`#flag`, `#include`). A `fn main()` there does not run in the page:
what comes first goes in the `on_mount()` of the component that it starts with.

A build is quick unless it is a release: `--release` compiles for size, leaves out the names
of functions and writes a `.gz` and a `.br` beside each file (the `.br` needs `node`). It is
what `-prod` is to V: `$if prod` is true, `assert` is left out, the file of an `$embed_file` is
in the module, and what V warns about is an error. A quick build only shows the warnings, and
an `$embed_file` is an error in it, as V would look for the file when the page asks for it.

A new build takes away what the one before wrote in `dist/`, and nothing else: a picture, or
the icon of the page, can be copied there. The page looks for its files at the root of the
site, so it can't be in a folder of it yet. Under a `Content-Security-Policy` it needs
`'wasm-unsafe-eval'` in `script-src`, and `'unsafe-inline'` in `style-src` for the styles of
the components.

An app that has no components in `src/` brings its module in `build/`, as
the two in [testdata](../../testdata) do.

### `serve` — see it

```sh
vcsr serve examples/counter --port 3000     # Ctrl-C to stop
```

A real per-core epoll server (vanilla), with the content types, the compression and the
caching that a `dist/` is made for. It takes up a new build by itself.

### `gen` and `wasm` — the parts

`vcsr gen <src>` writes a `<name>.gen.v` for each component of a folder, or of one
(`examples/counter/src/counter`): the plain V behind `view()`, for the native tests of a
component and for whoever wants to read it. The file of a component that is gone goes too.

`vcsr wasm <src>` compiles the module as `build` does, and stops there: a `core.wasm`, and a
`vcsr_host.js` whose `boot('./core.wasm')` runs it on a page of your own, and gives it what
the app exports for it to call (`@[export: 'name']`).
