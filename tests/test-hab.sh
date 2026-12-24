#!/bin/bash
# SPDX-License-Identifier: MIT
# Signing implementation and its regression tests live in cst-tools.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
tools=${CST_TOOLS_SOURCE:-$root/../../build-iot-gate-imx8pv2/workspace/sources/cst-tools}
[[ -f $tools/tests/test-hab.sh ]] || { echo 'Set CST_TOOLS_SOURCE to the cst-tools checkout' >&2; exit 1; }
exec bash "$tools/tests/test-hab.sh"
