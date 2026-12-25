# How long the front end takes

`parse_bench.v` measures the first two steps from a template to V: the parser and `slots`.

```sh
ln -s "$PWD" ~/.vmodules/vcsr        # once, so `import vcsr.*` resolves
v -prod run bench/parse_bench.v
```

V 0.5.3, x86_64 Linux, `-prod`, on a machine with other work to do:

| Template | parse | slots | both |
|---|---|---|---|
| a real one (192 B) | 19 µs | 33 µs | 52 µs |
| 500 rows written out (54 KB) | 8 ms | 9 ms | 17 ms |

So 200 components take some 10 ms, of a build in which V and clang take seconds. That is why
the parser allocates a string for each piece, where a `Slice {start, len}` into the source
would not: it would tie every piece to that source, to save what nobody can notice.

The large template allocates 17 MB, as `slots` builds the skeleton with `+=`. Nobody writes one
like that: rows are a `@for`, and each component has a template of its own (see
[docs/COMPONENTS.md](../docs/COMPONENTS.md#why-it-is-not-merged-into-the-parent)). If it ever
matters, measure first. With V 0.5.1 a `strings.Builder` passed as `mut` down the recursion was
16 times slower than `+=`.
