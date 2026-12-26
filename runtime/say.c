// What V says on stderr (a panic, eprintln), without the printf of the libc: that one knows
// every format there is, floating point too, and is a fifth of a small app. The build sends
// here only the calls whose format is one of the few below (see `say` in toolchain/wasm.v).
#include <stdarg.h>
#include <string.h>
#include <unistd.h>
#include "vcsr_host.h"

// digits writes `n` in the given base before `end`, and returns where it starts.
static char *digits(unsigned n, unsigned base, char *end) {
	do {
		*--end = "0123456789abcdef"[n % base];
		n /= base;
	} while (n);
	return end;
}

// vcsr_say knows %d, %s, %.*s and %p, and says what the printf of the libc would.
void vcsr_say(const char *format, ...) {
	va_list args;
	va_start(args, format);
	while (*format) {
		const char *text = format;
		size_t len = strcspn(format, "%");
		char number[12];
		char *end = number + sizeof number;
		format += len;
		if (len == 0) {
			int most = -1;
			if (*++format == '.') {
				most = va_arg(args, int);
				format += 2;
			}
			char kind = *format++;
			if (kind == 's') {
				text = va_arg(args, const char *);
				len = most < 0 ? strlen(text) : strnlen(text, most);
			} else {
				unsigned n = va_arg(args, unsigned);
				char *start;
				if (kind == 'p') {
					start = digits(n, 16, end);
					if (n) {
						*--start = 'x';
						*--start = '0';
					}
				} else {
					start = digits((int)n < 0 ? -n : n, 10, end);
					if ((int)n < 0) *--start = '-';
				}
				text = start;
				len = end - start;
			}
		}
		if (len) write(2, text, len);
	}
	va_end(args);
}
