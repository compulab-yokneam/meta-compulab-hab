# meta-compulab-hab

HABv4 signing for CompuLab i.MX8MP boards using Wrynose and
`u-boot-compulab` 2026.04. Signing scripts and identity management live in
the standalone Bash interface in CompuLab `cst-tools`. This layer supplies
recipe dependencies, configuration and deployment automation.

## Enable signing

From an initialized build environment:

```bash
bash ../sources/meta-compulab-hab/scripts/setup-hab.sh \
    --build-dir "$BUILDDIR" --tools /absolute/path/to/cst-tools
```

The wrapper invokes `compulab-hab setup`, then updates `conf/bblayers.conf`
and `conf/local.conf` in marked blocks, backing up originals as `.before-hab`.
Without `--tools`, it searches `CST_TOOLS_SOURCE`, `COMPULAB_HAB_TOOL`,
`$BUILDDIR/workspace/sources/cst-tools`, then PATH.

The standalone setup runs without terminal input. It verifies the pinned
NXP CST 4.0.1 archive, installs it at `$BUILDDIR/cst-4.0.1`, and generates
`$BUILDDIR/hab-identity` only when absent. New identities use four RSA 2048-bit
SRK CA certificates, CSF/image certificates, a ten-year lifetime and encrypted
private keys. Use `--key-bits 4096` for RSA 4096. The random password is stored
privately in `hab-identity/keys/key_pass.txt`. Back up the complete identity.
Repeated setup validates and reuses it. Inconsistent identities fail without
replacing keys or changing build configuration.

To use an existing identity, append `--identity /absolute/path/to/identity`.
This detects the RSA size, validates certificates, signing keys and SRK table,
and never modifies identity contents. Keep CST's sibling `crts/` and `keys/`
layout. See the cst-tools README for exact filenames and offline setup.
Host setup uses Bash, OpenSSL, curl, GNU tar/coreutils, awk, grep and flock,
plus the libraries needed by the supplied Linux x86-64 CST binaries.

Generated settings:

```bitbake
COMPULAB_HAB_ENABLE = "1"
COMPULAB_HAB_KEY_DIR = "${TOPDIR}/hab-identity"
COMPULAB_HAB_KEY_BITS = "2048"
COMPULAB_HAB_CST = "${TOPDIR}/cst-4.0.1/linux64/bin/cst"
COMPULAB_HAB_SRKTOOL = "${TOPDIR}/cst-4.0.1/linux64/bin/srktool"
PREFERRED_VERSION_u-boot-compulab = "2026.04"
```

Without CST path overrides, the signing class uses executables staged through
`cst-tools-native` and its `imx-cst-native` dependency. The layer provides
target, native and SDK variants of the Bash scripts and NXP CST 4.0.1.
The layer depends on `meta-oe` and `meta-bsp-imx8mp`.

The `cst-tools` recipe fetches branch `cst-4.0.1-2026.04`. The new scripts must
be published there before a fresh remote build. For local development, add:

```bitbake
INHERIT += "externalsrc"
EXTERNALSRC:pn-cst-tools = "/absolute/path/to/cst-tools"
EXTERNALSRC:pn-cst-tools-native = "/absolute/path/to/cst-tools"
EXTERNALSRC:pn-nativesdk-cst-tools = "/absolute/path/to/cst-tools"
```

For reproducible releases, pin `SRCREV:pn-cst-tools`,
`SRCREV:pn-cst-tools-native` and `SRCREV:pn-nativesdk-cst-tools` to the
published commit containing the scripts. Passing `--tools` to setup selects
only the host setup tool; it does not change recipe source selection.

Signing paths must not contain whitespace, quotes or shell metacharacters.
Keys remain on the build host, outside recipe sources, work, deployment and
target packages. External signing inputs contribute to task checksums. Force
signing tasks to rebuild when replacing an externally installed CST binary.
The first SRK (source index 0) is selected.

## Bootloader

```bash
bitbake u-boot-compulab
```

U-Boot's binman signs SPL/DDR and its embedded FIT using CST. Standard
`/boot/flash.bin`, deployed `flash.bin`, `imx-boot` and UUU-tagged outputs
contain these signatures. The existing initial environment packaging remains.
Additional outputs under `tmp/deploy/images/${MACHINE}/`:

| Output | Contents |
|---|---|
| `flash.bin.signed` | Complete signed boot container |
| `hab/binman/u-boot-spl-mkimage.signed.bin` | Signed SPL and DDR firmware |
| `hab/binman/u-boot-fit.signed.bin` | Signed FIT with U-Boot, DTB, ATF and included TEE |
| `hab/binman/nxp.csf-config-txt.*` | CST configurations |
| `hab/binman/nxp.cst-input-data.*` | Exact authenticated data |
| `hab/binman/nxp.csf-output-blob.*` | CSF signatures |
| `hab/layout/` | Public stage data and offsets for standalone re-signing |

Both signatures are checked after compilation. The CompuLab SPL patch loads
the complete embedded FIT at `CONFIG_SPL_LOAD_FIT_ADDRESS`, validates its IVT
pointers and calls HAB before extracting payloads. Authentication failure is
fatal on closed devices. HAB retains its normal permissive behavior on open
devices, so inspect `hab_status` during testing. Other targets retain their
existing authentication path.

`bitbake compulab-bootloader` signs all selected
`COMPULAB_BOOTLOADER_MACHINES`, including `flash.bin-with-env`. Compressed
and manufacturing names are retained; each machine gets a signed container,
CST sidecars and `hab/layout/` under `compulab-bootloader/mfg/<machine>/`.

## Kernel, Linux FIT and public fuse values

```bash
bitbake compulab-hab-artifacts
```

This builds the bootloader/kernel dependencies, signs an uncompressed ARM64
`Image`, and exports SRK values after checking the certificates against the
configured table. It does not regenerate keys. Additional deployment outputs:

| Output | Contents |
|---|---|
| `Image.signed` | Kernel, zero padding, IVT and CSF |
| `Image.signed.data` | Authenticated data including IVT |
| `Image.signed.csf.txt`, `Image.signed.csf.bin` | CST configuration and signature |
| `hab_auth_img.cmd` | Authentication address, size and IVT offset |
| `SRK_1_2_3_4_table.bin`, `SRK_1_2_3_4_fuse.bin` | Checked public SRK table and 32-byte hash |
| `fuse.out` | Text with i.MX8MP SRK_HASH programming commands |

The default kernel address is `COMPULAB_HAB_KERNEL_ADDRESS = "0x40400000"`.
The IVT is placed after the 4 KiB aligned runtime `image_size` from the Image
header, including zero padding for BSS. Old Images with zero size use the
U-Boot 16 MiB fallback. The header is preserved.
Load `Image.signed` at the configured address, run the command in
`hab_auth_img.cmd`, and run `booti` only if authentication succeeds. A raw
Image signature does not cover a separately loaded DTB, overlays or initramfs.

When `COMPULAB_FITIMAGE = "1"`, the recipe also depends on
`linux-yocto-fitimage:do_deploy` and signs the resulting `fitImage`.
Alternatively set `COMPULAB_HAB_FIT_IMAGE` to an existing embedded-data FIT
and arrange its producer dependency as needed. The default FIT load address
is `COMPULAB_HAB_FIT_ADDRESS = "0x48000000"`.
Outputs are `fitImage.signed`, its `.data`, `.csf.txt`, `.csf.bin` sidecars,
and `hab_auth_fit.cmd`.

FIT signing wraps the entire embedded-data FIT in HABv4 IVT/CSF authentication.
External-data FITs (`mkimage -E`) are rejected. This is distinct from FIT
signature-node verification. Load the signed FIT at the signing address,
authenticate with the generated command, and call `bootm` only on success.
The existing board boot script is not changed automatically.

Optionally add `compulab-hab-artifacts` to `IMAGE_INSTALL`. It installs the
signed bootloader, kernel, command files and `fuse.out` under `/boot`, plus
the signed FIT when enabled. Its `cst-tools` dependency provides
`/usr/bin/compulab-hab`. Neither package contains keys. No command programs
fuses or closes a device; `fuse.out` is only a text file. UEFI/GRUB signing
is outside this integration.

## Standalone Bash use

From the cst-tools checkout, without BitBake:

```bash
identity=/absolute/path/to/signing/hab-identity
./compulab-hab --identity "$identity" kernel Image Image.signed 0x40400000
./compulab-hab --identity "$identity" fit fitImage fitImage.signed 0x48000000
./compulab-hab --identity "$identity" flash flash.bin flash.bin.signed ./hab/layout
./compulab-hab --identity "$identity" fuses "$identity" ./public-fuses
```

The flash layout must come from the exact HAB-enabled binman build that
produced the supplied container. The tool verifies the bytes and IVT pointers
before replacing reserved CSF areas. To prepare and sign a bootloader build
entirely outside Yocto, use the `prepare`, `check-bootloader` and
`export-layout` commands documented in cst-tools. A plain non-HAB container
must first be rebuilt with the required HAB layout.

## Host checks

```bash
CST_TOOLS_SOURCE=/absolute/path/to/cst-tools ./tests/test-hab.sh
./tests/test-layer-config.py
CST_TOOLS_SOURCE=/absolute/path/to/cst-tools ./tests/test-setup-hab.py "$BUILDDIR/cst-4.0.1"
./tests/test-spl-hab.py /path/to/unpatched/u-boot-compulab-2026.04
```

The signing tests live with cst-tools. Its `tests/test-real-hab.sh` additionally
exercises actual CST with a fresh temporary identity and optional real
bootloader/Image/FIT inputs. The layer's setup test checks unattended
identity generation/reuse and configuration idempotence. The SPL test checks
the patched hook with a mocked HAB ROM API. Optional layer tests use Python;
all production signing and setup scripts are Bash.
Host checks do not replace HAB authentication and boot validation on a board.
