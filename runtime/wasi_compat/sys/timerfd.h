/* vcsr WASI compat: V's `time` (and what imports it: rand, json2) includes <sys/timerfd.h> on Linux,
 * but wasi-libc (wasip1) does not ship it. Defer to the real header if the
 * sysroot ever gains one; otherwise provide nothing (vcsr's wasm code uses none
 * of its declarations). See runtime/wasi_compat/README.md. */
#if __has_include_next(<sys/timerfd.h>)
#include_next <sys/timerfd.h>
#endif
