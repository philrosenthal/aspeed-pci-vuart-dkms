#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Run only against a disposable, fully built kernel tree (CI's pinned tags).
# Legacy mode temporarily removes just the accessor from its Module.symvers;
# never run that mode against installed or concurrently-used kernel headers.
# Usage: dev/test-8250-modpost.sh KERNEL_BUILD_DIR MODULE_DIR line|pointer
set -euo pipefail

kernel=$(cd "${1:?kernel build directory required}" && pwd)
module=$(cd "${2:?built module directory required}" && pwd)
mode=${3:?expected line or pointer API required}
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
if [[ $mode == pointer ]]; then
    if awk -v symbol="$symbol" '$NF == symbol { found=1 } END { exit !found }' "$scratch/imports"; then
        echo "Native pointer module unexpectedly imports $symbol" >&2
        exit 1
    fi
    if awk -v symbol="$symbol" '$2 == symbol { found=1 } END { exit !found }' "$symvers"; then
        echo "Pinned native pointer kernel unexpectedly exports $symbol" >&2
        exit 1
    fi
    echo "PASS native module and kernel do not import/export $symbol"
    exit 0
fi
[[ $mode == line ]]
# Positive control: the existing warning-free build really depends on this
# export, and its complete symbol table has exactly one matching entry.
awk -v symbol="$symbol" '$NF == symbol { found=1 } END { exit !found }' "$scratch/imports"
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
grep -Eq 'ERROR: modpost: "serial8250_get_port" \[.*8250_aspeed_pci\.ko\] undefined!' "$scratch/negative.log"
[[ ! -e $scratch/module/8250_aspeed_pci.ko ]]
# Restore before reporting success and check the complete file, not merely
# the presence of the one symbol. The trap also restores on early failure.
cp -p "$scratch/original.symvers" "$symvers"
cmp "$scratch/original.symvers" "$symvers"
restore=0
echo "PASS missing legacy accessor rejected by real modpost; export table restored"
