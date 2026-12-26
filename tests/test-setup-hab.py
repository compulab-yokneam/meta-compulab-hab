#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Integration checks with the actual supplied CST package; no terminal input.

Usage: tests/test-setup-hab.py /path/to/build/cst-4.0.1
The verified cst-4.0.1.tgz must be alongside that directory.
"""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

layer = Path(__file__).resolve().parents[1]
tools = Path(os.environ.get("CST_TOOLS_SOURCE", str(layer / "../../build-iot-gate-imx8pv2/workspace/sources/cst-tools"))).resolve()
cst = Path(sys.argv[1]).resolve()
archive = cst.with_name("cst-4.0.1.tgz")
assert cst.is_dir() and archive.is_file(), "Supply the deployed NXP CST directory"


def setup(build, *args, ok=True):
    result = subprocess.run(["bash", str(layer / "scripts/setup-hab.sh"),
                             "--build-dir", str(build), "--tools", str(tools), *map(str, args)],
                            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE)
    assert (result.returncode == 0) == ok, result.stderr.decode()


def snapshot(root):
    return {str(p.relative_to(root)): p.read_bytes() for p in root.rglob("*") if p.is_file()}


with tempfile.TemporaryDirectory(prefix="hab-setup-test.") as directory:
    root = Path(directory)
    (root / "conf").mkdir()
    local = root / "conf/local.conf"
    layers = root / "conf/bblayers.conf"
    local.write_text('MACHINE = "iot-gate-imx8pv2"\n')
    layers.write_text('BBLAYERS = ""\n')
    # Exercise installation from the verified archive, not just reuse of tools.
    (root / "cst-4.0.1.tgz").symlink_to(archive)

    # A typo in an existing-identity path must not trigger key generation.
    setup(root, "--identity", root / "absent", ok=False)
    assert not (root / "hab-identity").exists()
    assert "COMPULAB_HAB_ENABLE" not in local.read_text()

    setup(root)
    identity = root / "hab-identity"
    original_identity = snapshot(identity)
    original_local = local.read_bytes()
    original_layers = layers.read_bytes()
    assert (identity / "keys/key_pass.txt").stat().st_mode & 0o777 == 0o600
    password = (identity / "keys/key_pass.txt").read_bytes()
    lines = password.splitlines()
    assert len(lines) == 2 and lines[0] == lines[1] and len(lines[0]) == 64
    assert password not in original_local
    hab_include = "require conf/distro/include/compulab-hab.inc"
    assert local.read_text().splitlines().count(hab_include) == 1
    managed = local.read_text().split("# BEGIN compulab-hab setup\n", 1)[1].split("# END compulab-hab setup", 1)[0]
    assert managed == hab_include + "\n"

    setup(root)
    assert snapshot(identity) == original_identity
    assert local.read_bytes() == original_local and layers.read_bytes() == original_layers

    # Migrate standalone FIT/HAB includes into the managed block without
    # re-including the FIT producer, changing keys or overwriting backups.
    original_backup = local.with_name("local.conf.before-hab").read_bytes()
    # Older setup versions wrote all common defaults into local.conf.
    old_settings = '''COMPULAB_HAB_ENABLE = "1"
COMPULAB_HAB_KEY_DIR = "${TOPDIR}/hab-identity"
COMPULAB_HAB_KEY_BITS = "2048"
COMPULAB_HAB_CST = "${TOPDIR}/cst-4.0.1/linux64/bin/cst"
COMPULAB_HAB_SRKTOOL = "${TOPDIR}/cst-4.0.1/linux64/bin/srktool"
PREFERRED_VERSION_u-boot-compulab = "2026.04"
'''
    local.write_text(local.read_text().replace(hab_include + "\n", old_settings))
    setup(root)
    assert local.read_bytes() == original_local
    assert snapshot(identity) == original_identity
    for include_name in ("compulab-fitimage.inc", "compulab-hab-fitimage.inc", "compulab-hab.inc"):
        local.write_text(f"require conf/distro/include/{include_name}\n" + local.read_text())
        setup(root)
        assert local.read_bytes() == original_local
        assert snapshot(identity) == original_identity
        assert local.with_name("local.conf.before-hab").read_bytes() == original_backup

    # Preserve comments and unrelated settings while removing duplicates.
    local.write_text("  include conf/distro/include/compulab-fitimage.inc # Existing FIT setup\n"
                     "# require conf/distro/include/compulab-fitimage.inc\n"
                     'COMPULAB_HAB_FIT_ADDRESS = "0x49000000"\n' + local.read_text())
    setup(root)
    assert local.read_text().splitlines().count(hab_include) == 1
    assert "# Existing FIT setup\n" in local.read_text()
    assert "# require conf/distro/include/compulab-fitimage.inc\n" in local.read_text()
    assert 'COMPULAB_HAB_FIT_ADDRESS = "0x49000000"' in local.read_text()
    migrated_local = local.read_bytes()
    setup(root)
    assert local.read_bytes() == migrated_local
    assert snapshot(identity) == original_identity

    # Explicitly reuse an identity outside its default location.
    external = root / "existing-identity"
    identity.rename(external)
    setup(root, "--identity", external)
    assert snapshot(external) == original_identity
    assert not identity.exists()
    assert f'COMPULAB_HAB_KEY_DIR = "{external}"' in local.read_text()
    local_before_failure = local.read_bytes()

    # Missing private keys and a mismatched SRK table must fail closed.
    private = external / "keys/IMG1_1_sha256_2048_65537_v3_usr_key.pem"
    backup = private.with_suffix(".saved")
    private.rename(backup)
    setup(root, "--identity", external, ok=False)
    backup.rename(private)
    table = external / "crts/SRK_1_2_3_4_table.bin"
    original_table = table.read_bytes()
    table.write_bytes(b"invalid SRK table")
    setup(root, "--identity", external, ok=False)
    table.write_bytes(original_table)
    assert local.read_bytes() == local_before_failure
    assert snapshot(external) == original_identity

    # Exercise real CST signing, including encrypted-key password discovery.
    image = root / "test-Image"
    header = bytearray(64)
    header[16:24] = (0x8000).to_bytes(8, "little")
    header[56:60] = b"ARM\x64"
    image.write_bytes(header + b"HAB setup test input\n")
    output = root / "test-Image.signed"
    env = dict(os.environ, CST=str(cst / "linux64/bin/cst"),
               SRK_TABLE=str(table),
               CSF_KEY=str(external / "crts/CSF1_1_sha256_2048_65537_v3_usr_crt.pem"),
               IMG_KEY=str(external / "crts/IMG1_1_sha256_2048_65537_v3_usr_crt.pem"))
    subprocess.run([str(tools / "compulab-hab"), "kernel",
                    str(image), str(output), "0x40400000"], env=env,
                   stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, check=True)
    assert output.stat().st_size == 0xa000
    with output.open("rb") as signed:
        signed.seek(0x8000)
        assert signed.read(4) == bytes.fromhex("d1002041")
    assert output.with_suffix(".signed.csf.bin").stat().st_size > 0

    # A non-default key size remains a local override and survives reuse.
    large_build = root / "rsa4096"
    (large_build / "conf").mkdir(parents=True)
    (large_build / "conf/local.conf").write_text('MACHINE = "iot-gate-imx8pv2"\n')
    (large_build / "conf/bblayers.conf").write_text('BBLAYERS = ""\n')
    (large_build / "cst-4.0.1.tgz").symlink_to(archive)
    setup(large_build, "--key-bits", "4096")
    large_local = large_build / "conf/local.conf"
    assert 'COMPULAB_HAB_KEY_BITS = "4096"' in large_local.read_text()
    assert "COMPULAB_HAB_KEY_DIR" not in large_local.read_text()
    large_config = large_local.read_bytes()
    large_identity = snapshot(large_build / "hab-identity")
    setup(large_build)
    assert large_local.read_bytes() == large_config
    assert snapshot(large_build / "hab-identity") == large_identity

print("Real CST setup checks passed: generation, identity reuse, failure handling and signing")
