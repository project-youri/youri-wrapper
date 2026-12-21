/* Youri: libhardware for the app namespace (see libcutils.c). The system HAL modules are not reachable from
 * an app, so every lookup reports "no such module" and the caller takes its fallback.
 * SPDX-License-Identifier: GPL-3.0-or-later */
#include <errno.h>
#include <stddef.h>

#define EXPORT __attribute__((visibility("default")))

EXPORT int hw_get_module(const char *id, const void **module) { (void)id; if (module) *module = NULL; return -ENOENT; }
EXPORT int hw_get_module_by_class(const char *class_id, const char *inst, const void **module)
{ (void)class_id; (void)inst; if (module) *module = NULL; return -ENOENT; }
