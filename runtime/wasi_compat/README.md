# runtime/wasi_compat — headers V expects that WASI lacks

`vcsr build` compiles V's generated C with wasi-sdk's clang, passing
`-I runtime/wasi_compat` (see `toolchain/wasm.v`). V's C includes POSIX headers on every
non-Windows target, and wasi-libc (`wasm32-wasip1`) is missing or rejects a few of them:

| header        | in wasi-libc            | shim here                                      |
|---------------|-------------------------|------------------------------------------------|
| `netdb.h`     | missing                 | empty unless a real one exists (`#include_next`) |
| `termios.h`   | missing                 | same                                           |
| `sys/wait.h`  | missing                 | same                                           |
| `sys/ptrace.h`| missing                 | same                                           |
| `setjmp.h`    | `#error` without wasm EH | empty unless `__wasm_exception_handling__`     |
| `sys/timerfd.h` | missing (V's `time`, and with it `rand` and `json2`) | empty unless a real one exists |
| `stdio.h`     | there, but V declares `stdin`, `stdout` and `stderr` itself, and not as `const` | the real one, with those as V has them, for C of an app that includes it |
| `sys/syscall.h` | there, but V's `crypto.rand` expects a function after it that it defines for Linux alone | the real one, and that function, on `getentropy` |

`sys/mman.h`, `signal.h` and `sys/resource.h` are handled by wasi-libc's own
emulation libraries instead (`-D_WASI_EMULATED_{MMAN,SIGNAL,PROCESS_CLOCKS}` +
`-lwasi-emulated-*`).

The link also passes `-Wl,--stack-first -Wl,-z,stack-size=1114112`: the stack is the first
1088 KiB of the memory, and the data comes after it.

- **First**, because it grows down: running out of it is a trap (`memory access out of
  bounds`), and not data that changes on its own, as it is when the data comes before it.
- **1 MiB, and those 64 KiB**, for components that hold themselves: a quick build takes 0.5 to
  1.6 KB of it for each level, a release 0.2 to 0.7 KB. With those that take the least, Chrome's
  own stack ends first, after 1,300 levels or so. (None of the examples takes more than 11 KB in
  all.)
- V's `vmemcpy`/`vmemmove`/`vmemset`/`vmemcmp` take any pointer `<= 0xFFFF` for null and
  silently do nothing. No data is there, and the stack only gets there in its last 64 KiB.
  With clang's own 64 KiB of stack, all of it was: every array literal, copied from the
  stack, came out zeroed, and a map with text keys found nothing.
