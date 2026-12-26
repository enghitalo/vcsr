/* vcsr WASI compat: V's C declares `stdin`, `stdout` and `stderr` itself, as most systems have
 * them. In wasi-libc they are `const`, so clang would refuse C of an app that includes this
 * header: here they are declared as V does. See runtime/wasi_compat/README.md. */
#ifndef VCSR_WASI_STDIO_H
#define VCSR_WASI_STDIO_H

#define stdin vcsr_wasi_stdin
#define stdout vcsr_wasi_stdout
#define stderr vcsr_wasi_stderr
#include_next <stdio.h>
#undef stdin
#undef stdout
#undef stderr
extern FILE *stdin;
extern FILE *stdout;
extern FILE *stderr;

#endif
