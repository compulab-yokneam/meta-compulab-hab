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

# The optional include must connect the FIT producer, signer and image
# deployment without changing the default (disabled) layer configuration.
fit = data.createCopy()
fit.setVar("BBPATH", f"{root}:{root.parent / 'meta-bsp-imx8mp'}")
fit.setVar("OVERRIDES", "compulab-mx8mp:mcm-imx8pv2")
fit.setVar("TOPDIR", "/example/build")
bb.parse.handle(str(root / "conf/distro/include/compulab-hab.inc"), fit, include=True)
assert fit.getVar("COMPULAB_HAB_ENABLE") == "1"
assert fit.getVar("PREFERRED_VERSION_u-boot-compulab") == "2026.04"
assert fit.getVar("COMPULAB_HAB_KEY_DIR") == "/example/build/hab-identity"
assert fit.getVar("COMPULAB_HAB_KEY_BITS") == "2048"
assert fit.getVar("COMPULAB_HAB_CST") == "/example/build/cst-4.0.1/linux64/bin/cst"
assert fit.getVar("COMPULAB_HAB_SRKTOOL") == "/example/build/cst-4.0.1/linux64/bin/srktool"
assert fit.getVar("COMPULAB_FITIMAGE") == "1"
assert "compulab-hab-artifacts" in fit.getVar("CORE_IMAGE_EXTRA_INSTALL").split()
assert "linux-yocto-fitimage" in fit.getVar("CORE_IMAGE_EXTRA_INSTALL").split()
assert {"fitImage.signed", "hab_auth_fit.cmd"} <= set(fit.getVar("IMAGE_BOOT_FILES").split())
assert "compulab-hab-artifacts" in fit.getVar("WKS_FILE_DEPENDS").split()
assert fit.getVar("FIT_CONF_DEFAULT_DTB") == "mcm-imx8pv2.dtb"
assert data.getVar("COMPULAB_HAB_ENABLE") == "0"
assert not data.getVar("COMPULAB_FITIMAGE")
print("Optional HAB FIT generation, signing and image deployment configuration passed")

custom = data.createCopy()
custom.setVar("BBPATH", f"{root}:{root.parent / 'meta-bsp-imx8mp'}")
custom.setVar("COMPULAB_HAB_KEY_DIR", "/external/identity")
custom.setVar("COMPULAB_HAB_KEY_BITS", "4096")
custom.setVar("COMPULAB_HAB_CST", "/external/cst")
custom.setVar("COMPULAB_HAB_SRKTOOL", "/external/srktool")
bb.parse.handle(str(root / "conf/distro/include/compulab-hab.inc"), custom, include=True)
assert custom.getVar("COMPULAB_HAB_KEY_DIR") == "/external/identity"
assert custom.getVar("COMPULAB_HAB_KEY_BITS") == "4096"
assert custom.getVar("COMPULAB_HAB_CST") == "/external/cst"
assert custom.getVar("COMPULAB_HAB_SRKTOOL") == "/external/srktool"
print("External identity and tool overrides preserved")
