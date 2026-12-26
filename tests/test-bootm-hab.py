#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Exercise the production bootm HAB wrapper with a mocked authentication API.

Usage: tests/test-bootm-hab.py /path/to/u-boot-compulab-2026.04
The supplied checkout is never modified. No ROM or hardware is accessed.
"""
from pathlib import Path
import subprocess
import sys
import tempfile

source = Path(sys.argv[1]).resolve()


def function(text, signature):
    start = text.index(signature)
    return text[start:text.index("\n}\n", start) + 3]


fit = (source / "boot/image-fit.c").read_text()
board = (source / "boot/image-board.c").read_text()
helpers = "\n".join([
    function(fit, "static int fit_parse_spec("),
    function(fit, "int fit_parse_conf("),
    function(fit, "int fit_parse_subimage("),
    function(board, "ulong genimg_get_kernel_addr_fit("),
    function(board, "ulong genimg_get_kernel_addr("),
])

prefix = r'''
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CONFIG_IMX_HAB 1
#define CONFIG_FIT 1
#define CONFIG_LEGACY_IMAGE_FORMAT 1
#define CONFIG_IS_ENABLED(x) CONFIG_##x
#define CMD_RET_FAILURE 1
#define IMAGE_FORMAT_LEGACY 1
#define IMAGE_FORMAT_FIT 2
#define debug(...) ((void)0)
typedef unsigned long ulong;
struct cmd_tbl { int unused; };
struct legacy_img_hdr { int unused; };
struct bootm_info {
    const char *addr_img, *conf_ramdisk, *conf_fdt;
    int argc;
    char *const *argv;
};
static ulong image_load_addr;
static ulong expected_addr;
static int image_format, auth_result, auth_calls, boot_calls;
static const char *expected_spec;
static ulong hextoul(const char *s, char **end) { return strtoul(s, end, 16); }
static int genimg_get_format(const void *p) {
    return (ulong)p == expected_addr ? image_format : 0;
}
static uint32_t fit_get_size(const void *p) {
    if ((ulong)p != expected_addr) exit(2);
    return 0x1059ffc;
}
static uint32_t image_get_image_size(const struct legacy_img_hdr *p) {
    if ((ulong)p != expected_addr) exit(2);
    return 0x8000;
}
int authenticate_image(uint32_t addr, uint32_t size) {
    if (addr != expected_addr || size != (image_format == IMAGE_FORMAT_FIT ? 0x1059ffc : 0x8000))
        exit(2);
    ++auth_calls;
    return auth_result;
}
static void bootm_init(struct bootm_info *bmi) { memset(bmi, 0, sizeof(*bmi)); }
static int bootm_run(struct bootm_info *bmi) {
    if (expected_spec ? (!bmi->addr_img || strcmp(bmi->addr_img, expected_spec)) : bmi->addr_img != NULL)
        exit(2);
    ++boot_calls;
    return 0;
}
static int do_bootm_subcommand(struct cmd_tbl *c, int f, int n, char *const a[]) { return 99; }
'''

suffix = r'''
static int check(const char *spec, ulong addr, int format, int reject) {
    char *args[] = { "bootm", (char *)spec, NULL };
    image_load_addr = 0x40400000;
    expected_addr = addr;
    expected_spec = spec;
    image_format = format;
    auth_result = reject;
    auth_calls = boot_calls = 0;
    int rc = do_bootm(NULL, 0, spec ? 2 : 1, args);
    int failure = reject || !format;
    if (rc != failure || auth_calls != !!format || boot_calls != !failure) {
        fprintf(stderr, "wrong routing: %s rc=%d auth=%d boot=%d\n",
                spec ? spec : "<default>", rc, auth_calls, boot_calls);
        return 1;
    }
    return 0;
}
int main(void) {
    if (check("0x48000000", 0x48000000, IMAGE_FORMAT_FIT, 0) ||
        check("0x48000000#conf-base#conf-overlay", 0x48000000, IMAGE_FORMAT_FIT, 0) ||
        check("0x48000000:kernel-1", 0x48000000, IMAGE_FORMAT_FIT, 0) ||
        check("#conf-base", 0x40400000, IMAGE_FORMAT_FIT, 0) ||
        check(":kernel-1", 0x40400000, IMAGE_FORMAT_FIT, 0) ||
        check(NULL, 0x40400000, IMAGE_FORMAT_FIT, 0) ||
        check("0x48000000", 0x48000000, IMAGE_FORMAT_LEGACY, 0) ||
        check(NULL, 0x40400000, IMAGE_FORMAT_LEGACY, 0) ||
        check("0x48000000#conf-base", 0x48000000, IMAGE_FORMAT_FIT, 1) ||
        check("0x48000000", 0x48000000, IMAGE_FORMAT_LEGACY, 1) ||
        check("0x48000000#conf-base", 0x48000000, 0, 0))
        return 1;
    return 0;
}
'''

with tempfile.TemporaryDirectory(prefix="hab-bootm-test-") as directory:
    work = Path(directory)
    command = (source / "cmd/bootm.c").read_text()
    code = prefix + helpers + function(command, "int do_bootm(") + suffix
    (work / "test.c").write_text(code)
    subprocess.run(["cc", "-std=gnu11", "-Wall", "-Werror", "-O2", "-o", str(work / "test"), str(work / "test.c")], check=True)
    result = subprocess.run([str(work / "test")], capture_output=True)
    assert result.returncode == 0, result.stderr.decode()

print("bootm HAB tests passed: FIT addresses/configurations/subimages, defaults, legacy images and authentication failure")
