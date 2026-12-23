/* Shortest number printing, as V8 does it. */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <caml/alloc.h>
#include <caml/mlvalues.h>

static int is_power_of_two(double x) {
  uint64_t bits;
  memcpy(&bits, &x, 8);
  return (bits & 0xfffffffffffffull) == 0;
}

/* JavaScript notation of a finite, non-integral or very large number: the fewest significant
 * digits that read back unchanged, exponents only below 1e-6 and from 1e21. */
value questlog_print(double x) {
  char digits[32], text[48], *out = text;
  int precision = fabs(x) < 1e-290 ? 0 : 14;
  for (;; precision++) {
    snprintf(digits, sizeof digits, "%.*e", precision, x);
    if (precision == 16 || strtod(digits, NULL) == x) break;
    /* Below a power of two the spacing halves, so the next decimal up may still read back. */
    if (precision == 15 && is_power_of_two(x)) {
      char *last = strchr(digits, 'e') - 1;
      if (*last != '9') {
        ++*last;
        if (strtod(digits, NULL) == x) break;
      }
    }
  }

  char *scan = digits, mantissa[20];
  int count = 0;
  /* The program around this library may have a locale with another decimal point. */
  if (*scan == '-') *out++ = *scan++;
  for (; *scan != 'e'; scan++)
    if (*scan >= '0' && *scan <= '9') mantissa[count++] = *scan;
  int point = atoi(scan + 1) + 1;
  while (count > 1 && mantissa[count - 1] == '0') count--;

  if (point > 21 || point <= -6) {
    *out++ = mantissa[0];
    if (count > 1) *out++ = '.';
    memcpy(out, mantissa + 1, count - 1);
    out += count - 1;
    snprintf(out, (size_t)(text + sizeof text - out), "e%+d", point - 1);
    return caml_copy_string(text);
  }
  if (point <= 0) {
    *out++ = '0';
    *out++ = '.';
    for (int i = point; i < 0; i++) *out++ = '0';
  }
  for (int i = 0; i < count || i < point; i++) {
    if (i == point && i > 0) *out++ = '.';
    *out++ = i < count ? mantissa[i] : '0';
  }
  *out = 0;
  return caml_copy_string(text);
}

