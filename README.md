# vcsr

Web pages from components written in [V](https://vlang.io). `vcsr build` compiles a folder of
them to one WebAssembly module and the page around it: no server renders anything, and a
click changes only the text, the attribute or the row that it is about.

![The components example: a playlist whose rows, stars and search are components](examples/components/screenshot.png)

- **A component is V, HTML and CSS**, in three files that editors know. The V is a struct, its
  fields and its methods.
- **It is compiled, not interpreted.** Templates are checked when you build: a name that does
  not exist or a value of the wrong type is an error with the line.
- **No virtual DOM.** A signal knows who reads it, so a write runs just those.
- **Files that any server can send.** Names with a hash, `.br` and `.gz`, ready for
  [vanilla](https://github.com/enghitalo/vanilla), which `vcsr serve` runs.

It is a young project: [docs/STATUS.md](docs/STATUS.md) says what works, what is checked in a
browser, and what is not there. Below are [a first app](#a-first-app), what
[V can do in a page](#what-v-can-do-in-a-page), and [the other documents](#documents).

## Install

You need Linux, git and

| | for | version |
|---|---|---|
| [V](https://github.com/vlang/v) | everything | the commit in [.v-version](.v-version), or V's master: both are checked every day |
| a [wasi-sdk](https://github.com/WebAssembly/wasi-sdk/releases) | `vcsr build` | 34, in `/opt/wasi-sdk` or where `WASI_SDK` says |
| [Node](https://nodejs.org) | the `.br` files of a release; the tests | 24 |

```sh
v install enghitalo.vanilla                       # the HTTP server
git clone https://github.com/enghitalo/vcsr       # keep the name: V finds its modules by it
cd vcsr
make install                                      # → ~/.local/bin/vcsr (or PREFIX=…)
```

`vcsr` compiles apps with the sources in that folder, so leave it there. `vcsr update` brings
both up to date.

## A first app

Two files. `hello/src/hello.v` is what it knows and does:

```v
module main

import vcsr { Signal, signal }

@[vcsr.Component]
struct Hello {
mut:
	name  &Signal[string] = signal('you')
	count &Signal[int]    = signal(0)
}

fn (mut h Hello) greet() {
	h.count.set(h.count.get() + 1)
}
```

`hello/src/hello.html` is what it shows:

```html
<main>
  <label>Name <input @bind="name"></label>
  <button @click="greet">Greet</button>
  <p @if="count > 0">Hello, {{ name }}! That is {{ count }} so far.</p>
</main>
```

```sh
vcsr build hello         # hello/src → hello/dist
vcsr serve hello         # http://localhost:3000
```

With a `hello/src/hello.css` it has styles too, which are only for this component.
`vcsr build --release` makes the module small: that of the
[counter](examples/counter) is 57 KB, and 20 KB with brotli.

From here, [docs/COMPONENTS.md](docs/COMPONENTS.md) has all that a template and a component
can do, and the [examples](examples) are apps to build, open and take apart. An app of several
pages is [examples/router](examples/router).

## What V can do in a page

The language and most of its library work as they do anywhere: maps, interfaces, sum types,
`json2`, `regex`, `math.big`, `crypto.sha256`… ([testdata/library](testdata/library) is a
page of them, checked in Chrome). `time.now()` is the browser's clock, in UTC, `rand` starts
from it, `crypto.rand` gets its bytes from the browser, and `println` writes to its console.

What a page does not give a program:

- **Threads** (`spawn`, a channel that waits), waiting (`time.sleep` returns at once), files
  and sockets. They compile, and are errors when the program gets there.
- **The browser's own functions**, like `fetch` and `localStorage`: a component can't call
  them yet ([what that needs](docs/WASM.md#what-is-not-there-the-rest-of-the-browser)).
- **A function that captures** (`fn [x] () { … }`, or a method as a value): with V 0.5.3 it is
  an error of the build. A newer V has room for 256 of each type, and nothing gives one back,
  so a handler that makes one each time it runs comes to an end.
- **Memory back.** The module has no garbage collector, so what V allocates stays until the
  page is closed.

## Documents

| | |
|---|---|
| [docs/COMPONENTS.md](docs/COMPONENTS.md) | the guide: components, templates, props and events, life, routes |
| [docs/STATUS.md](docs/STATUS.md) | what works, where it is checked, what is not there |
| [cmd/vcsr/README.md](cmd/vcsr/README.md) | the commands, and what `app.json` can say |
| [docs/SERVING.md](docs/SERVING.md) | the files of a `dist/`, and a server of your own for them |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | how vcsr works, and why so |
| [docs/WASM.md](docs/WASM.md) | what the module and the page ask of each other, and how V gets there |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to work on vcsr: the tests, the rules |
| [CHANGELOG.md](CHANGELOG.md) · [docs/ROADMAP.md](docs/ROADMAP.md) | what changed, and what is next |

## What vcsr is not

- **A server that renders**, or a page that is there before its module is. The server sends
  files.
- **A change to V.** vcsr writes plain V, and the `v` that you have compiles it.

## License

[MIT](LICENSE)
