#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Check the module's use of serial8250_get_port() against a fully built kernel
# tree, whichever 8250 port API that kernel has. With the pointer API the
# module must not import the symbol. With the line-number API it must, and
# modpost must reject the module if the kernel does not export it.
#
# Use a disposable tree: the line-number check removes the symbol from its
# Module.symvers for a moment. Never run this against installed headers.
# Usage: dev/test-8250-modpost.sh KERNEL_BUILD_DIR MODULE_DIR
set -euo pipefail

kernel=$(cd "${1:?kernel build directory required}" && pwd)
module=$(cd "${2:?built module directory required}" && pwd)
header=$kernel/include/linux/serial_8250.h
symvers=$kernel/Module.symvers
symbol=serial8250_get_port
[[ -s $symvers && -s $module/8250_aspeed_pci.ko ]]

scratch=$(mktemp -d)
restore=0
cleanup() {
    if (( restore )); then
        # This file must remain the original, complete export table.
        mv -f "$scratch/original.symvers" "$symvers"
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

nm -u "$module/8250_aspeed_pci.ko" > "$scratch/imports"
imports_symbol() {
    awk -v symbol="$symbol" '$NF == symbol { found=1 } END { exit !found }' "$scratch/imports"
}

# Read the API from the kernel's declaration, not from the module's own probe
# or the kernel version, so that this checks the probe and needs no updates
# for new kernels.
if grep -Eq '^struct uart_8250_port \*serial8250_register_8250_port\(' "$header"; then
    if imports_symbol; then
        echo "The module imports $symbol, but this kernel has the pointer API" >&2
        exit 1
    fi
    echo "PASS pointer API: the module does not import $symbol"
    exit 0
elif ! grep -Eq '^int serial8250_register_8250_port\(' "$header"; then
    echo "Unknown declaration of serial8250_register_8250_port() in $header" >&2
    exit 1
fi

# Positive control: the existing warning-free build really depends on this
# export, and its complete symbol table has exactly one matching entry.
imports_symbol || { echo "The module does not import $symbol" >&2; exit 1; }
awk -v symbol="$symbol" '$2 == symbol { n++ } END { exit n != 1 }' "$symvers"

# Fresh M= directory means no stale .ko or cached modpost success can pass.
mkdir "$scratch/module"
cp "$module/Makefile" "$module/8250_aspeed_pci.c" "$module/8250_pcilib.h" "$scratch/module/"
cp -p "$symvers" "$scratch/original.symvers"
awk -v symbol="$symbol" '$2 != symbol' "$symvers" > "$scratch/stripped.symvers"
[[ -s $scratch/stripped.symvers ]]
restore=1
cp "$scratch/stripped.symvers" "$symvers"

# Leave declarations and compiler settings unchanged. Require real modpost to
# reject the module, not merely a failing compile or a warning-mode success.
if make -C "$kernel" M="$scratch/module" W=1 KBUILD_MODPOST_WARN= KBUILD_EXTRA_SYMBOLS= modules \
        > "$scratch/negative.log" 2>&1; then
    cat "$scratch/negative.log"
    echo "Expected modpost failure, but module build succeeded" >&2
    exit 1
fi
cat "$scratch/negative.log"
# The wording of the message differs between kernel versions.
if ! grep -Eq "ERROR: modpost: .*\b$symbol\b.* undefined!" "$scratch/negative.log"; then
    echo "The build failed for another reason than the missing $symbol export" >&2
    exit 1
fi
[[ ! -e $scratch/module/8250_aspeed_pci.ko ]]
# Restore before reporting success and check the complete file, not merely
# the presence of the one symbol. The trap also restores on early failure.
cp -p "$scratch/original.symvers" "$symvers"
cmp "$scratch/original.symvers" "$symvers"
restore=0
echo "PASS line-number API: modpost rejects the module without the $symbol export"
