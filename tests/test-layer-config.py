#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check Wrynose layer configuration using the sibling BitBake checkout."""
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root.parent / "bitbake/lib"))
import bb.data
import bb.parse

data = bb.data.init()
data.setVar("LAYERDIR", str(root))
data.setVar("BBPATH", str(root))
bb.parse.handle(str(root / "conf/layer.conf"), data)
assert data.getVar("LAYERSERIES_COMPAT_hablayer") == "wrynose"
assert "compulab-bsp-imx8mp" in data.getVar("LAYERDEPENDS_hablayer").split()
assert str(root / "recipes-") in data.getVar("BBFILES")
assert data.getVar("COMPULAB_HAB_ENABLE") == "0"
assert not data.getVar("INHERIT")
assert not data.getVar("ROOTFS_POSTPROCESS_COMMAND")
assert not data.getVar("PREFERRED_VERSION_u-boot-compulab")
print("Wrynose layer configuration passed")
