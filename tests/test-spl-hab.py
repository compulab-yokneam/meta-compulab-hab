#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Compile the upstream production pre-load hook with a mocked HAB ROM API.

Usage: tests/test-spl-hab.py /path/to/u-boot-compulab-2026.04
No source files in the supplied checkout are modified.
"""
import os
import pathlib
import subprocess
import sys
import tempfile

root = pathlib.Path(__file__).resolve().parents[1]
source = pathlib.Path(sys.argv[1]).resolve()
signing_class = (root / "classes/compulab-hab-signing.bbclass").read_text()
guard = signing_class.split("compulab_hab_check_uboot() {", 1)[1].split("\n}\n", 1)[0]
with tempfile.TemporaryDirectory(prefix="compulab-spl-hab-") as directory:
    work = pathlib.Path(directory)
    target = work / "arch/arm/mach-imx/spl.c"
    target.parent.mkdir(parents=True)
    target.write_bytes((source / "arch/arm/mach-imx/spl.c").read_bytes())
    (work / "cmd").mkdir()
    (work / "cmd/bootm.c").write_bytes((source / "cmd/bootm.c").read_bytes())
    # Check the source requirement against complete and incomplete checkouts.
    def check_guard(enabled):
        return subprocess.run(["bash", "-c", "bbfatal() { exit 1; }; check() {" + guard + "\n}; check"],
                              env=dict(os.environ, S=str(work), COMPULAB_HAB_ENABLE=enabled),
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode

    assert check_guard("0") == 0
    assert check_guard("1") == 0, "Use U-Boot with both upstream HAB fixes"
    for required in (target, work / "cmd/bootm.c"):
        original = required.read_bytes()
        required.write_text("/* Upstream HAB hook missing. */\n")
        assert check_guard("0") == 0
        assert check_guard("1") != 0
        required.write_bytes(original)
    text = target.read_text()
    body = text.split("void *spl_load_simple_fit_fix_load(const void *fit)\n{", 1)[1]
    body = body.split("#endif", 1)[0] + "\n#endif\n}\n"
    align_body = text.split("ulong board_spl_fit_size_align(ulong size)\n{", 1)[1].split("\n}\n", 1)[0]
    buffer_body = text.split("void *board_spl_fit_buffer_addr(ulong fit_size, int sectors, int bl_len)\n{", 1)[1].split("\n}\n", 1)[0]
    harness = r'''
#define _GNU_SOURCE
#include <assert.h>
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#define CONFIG_IMX_HAB 1
#define CONFIG_TARGET_COMPULAB_IMX8MP 1
#define CONFIG_SPL_LOAD_FIT_ADDRESS 0x44000000UL
#define CONFIG_CSF_SIZE 0x2000
#define CONFIG_SYS_BOOTM_LEN 0x2000000
#define CONFIG_TEXT_BASE 0x40200000
#define ARCH_DMA_MINALIGN 64
#define IS_ENABLED(x) (x)
typedef unsigned long ulong;
#define IVT_SIZE 0x20
#define IVT_HEADER_MAGIC 0xd1
#define ALIGN(x, a) (((x) + (a) - 1) & ~((a) - 1))
typedef uint8_t u8;
struct ivt_header { uint8_t magic; uint16_t length; uint8_t version; } __attribute__((packed));
struct ivt { struct ivt_header hdr; uint32_t entry, reserved1, dcd, boot, self, csf, reserved2; };
static jmp_buf failed;
static int rom_calls, rom_result;
static unsigned long fdt_totalsize(const void *fit) { (void)fit; return 0x1000; }
static void panic(const char *message) { (void)message; longjmp(failed, 1); }
static int imx_hab_authenticate_image(uint32_t address, uint32_t size, uint32_t offset) {
    assert(address == CONFIG_SPL_LOAD_FIT_ADDRESS);
    assert(size == 0x3000);
    assert(offset == 0x1000);
    ++rom_calls;
    return rom_result;
}
void *spl_load_simple_fit_fix_load(const void *fit) {
'''
    harness += body
    harness += "ulong board_spl_fit_size_align(ulong size) {" + align_body + "\n}\n"
    harness += "void *board_spl_fit_buffer_addr(ulong fit_size, int sectors, int bl_len) {" + buffer_body + "\n}\n"
    harness += r'''
int main(void) {
    assert(board_spl_fit_size_align(5001) == 0x4000);
    assert(board_spl_fit_buffer_addr(0x4000, 1, 1) == (void *)CONFIG_SPL_LOAD_FIT_ADDRESS);
    assert(board_spl_fit_buffer_addr(0x4000, 32, 512) == (void *)CONFIG_SPL_LOAD_FIT_ADDRESS);
    if (!setjmp(failed)) { board_spl_fit_size_align(0x4000000); assert(0); }
    void *fit = mmap((void *)CONFIG_SPL_LOAD_FIT_ADDRESS, 0x4000,
                    PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    assert(fit == (void *)CONFIG_SPL_LOAD_FIT_ADDRESS);
    struct ivt *ivt = (struct ivt *)((char *)fit + 0x1000);
    ivt->hdr.magic = IVT_HEADER_MAGIC;
    ivt->self = CONFIG_SPL_LOAD_FIT_ADDRESS + 0x1000;
    ivt->csf = ivt->self + IVT_SIZE;
    assert(spl_load_simple_fit_fix_load(fit) == fit);
    assert(rom_calls == 1);
    rom_calls = 0;
    ivt->hdr.magic = 0;
    if (!setjmp(failed)) { spl_load_simple_fit_fix_load(fit); assert(0); }
    assert(rom_calls == 0);
    ivt->hdr.magic = IVT_HEADER_MAGIC;
    ivt->self++;
    if (!setjmp(failed)) { spl_load_simple_fit_fix_load(fit); assert(0); }
    assert(rom_calls == 0);
    ivt->self--;
    ivt->csf++;
    if (!setjmp(failed)) { spl_load_simple_fit_fix_load(fit); assert(0); }
    assert(rom_calls == 0);
    ivt->csf--;
    rom_result = 1;
    if (!setjmp(failed)) { spl_load_simple_fit_fix_load(fit); assert(0); }
    assert(rom_calls == 1);
    munmap(fit, 0x4000);
    puts("SPL HAB pre-load hook tests passed");
}
'''
    (work / "test.c").write_text(harness)
    subprocess.run(["cc", "-O2", "-fsanitize=undefined", "-o", str(work / "test"), str(work / "test.c")], check=True)
    subprocess.run([str(work / "test")], check=True)
