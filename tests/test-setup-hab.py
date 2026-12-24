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
    assert 'COMPULAB_HAB_CST = "${TOPDIR}/cst-4.0.1/linux64/bin/cst"' in local.read_text()

    setup(root)
    assert snapshot(identity) == original_identity
    assert local.read_bytes() == original_local and layers.read_bytes() == original_layers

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

print("Real CST setup checks passed: generation, identity reuse, failure handling and signing")
