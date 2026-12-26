/* vcsr WASI compat: V's `crypto.rand` (and what imports it, like math.big) gets its random
 * bytes from a C function that V defines for Linux alone, after including this header. Here
 * it takes them from WASI, whose bytes are those of the browser's `crypto`.
 * See runtime/wasi_compat/README.md. */
#ifndef VCSR_WASI_SYSCALL_H
#define VCSR_WASI_SYSCALL_H

#if __has_include_next(<sys/syscall.h>)
#include_next <sys/syscall.h>
#endif
#include <unistd.h>

static inline long v_crypto_getrandom(void *buf, size_t n) {
	return getentropy(buf, n) == 0 ? (long)n : -1;
}

#endif
