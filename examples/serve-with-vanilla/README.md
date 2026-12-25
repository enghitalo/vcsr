# Example: serve-with-vanilla

A server of your own for an app that vcsr built, with
[vanilla](https://github.com/enghitalo/vanilla):

```sh
vcsr build examples/counter --release
v run examples/serve-with-vanilla examples/counter/dist     # http://localhost:3000
```

To see an app as it is, `vcsr serve <app>` does the same. This is for a server that has other
things to answer beside the page: they go in the handler of [main.v](main.v), before the files.

It needs vanilla on V's module path (`v install enghitalo.vanilla`).

`static_assets.new` reads the folder once and has each answer ready, and `respond_into` gives
the one for a request. In them is what is easy to get wrong:

- `*.wasm` is `application/wasm`, or the browser does not compile it as it arrives;
- the `.br` or the `.gz` beside a file goes to a browser that takes it;
- a file with a hash in its name is kept for good, and the page is asked for each time, so a
  new build shows at once;
- an address of the app (`/recipes/7`) is the page, and a file that is not there is a 404;
- a file that did not change is a 304, a part of one is a 206, and `../` leads nowhere;
- a large file goes from the disk to the network with no copy (`sendfile`).

vanilla has the tests of that. That the files of vcsr are what it takes them for is in
[phase 09](../../tests/phase_09_vanilla_manifest_test.v), and `make test` compiles this example.
