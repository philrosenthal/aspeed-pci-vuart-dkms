#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Run the actual 8250 probe and shim with controlled, synthetic headers.

Requires Python 3, GNU make, a GNU11 C compiler and nm. No kernel or root
required. Set CC=clang to exercise the same suite with Clang. The Kbuild and
core fixtures are deliberately minimal; linking here is not kernel modpost.
"""

import itertools
import os
import re
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "dev/tests/8250-api"
CC = os.environ.get("CC", "gcc")
NM = shlex.split(os.environ.get("NM", "nm"))
API = ("register_8250_port", "unregister_port", "suspend_port", "resume_port")
UNSUPPORTED = "Unsupported 8250 port API or unusable kernel build headers"


def run(args, *, failure=None):
    result = subprocess.run([str(arg) for arg in args], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if failure is None:
        ok = result.returncode == 0
    else:
        ok = result.returncode != 0 and failure in result.stdout
    if not ok:
        raise RuntimeError(f"{shlex.join(map(str, args))}: rc={result.returncode}, "
                           f"expected {failure or 'success'}\n{result.stdout}")
    return result.stdout


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def write_stubs(kernel):
    linux = kernel / "include/linux"
    linux.mkdir(parents=True)
    for header in ("compiler_types.h", "module.h"):
        (linux / header).write_text("/* intentionally empty */\n")
    (linux / "types.h").write_text("typedef unsigned char u8;\n#define __iomem\n")
    (linux / "pci.h").write_text("""#define PCI_STD_NUM_BARS 6
#define IORESOURCE_MEM 0x200
#define EINVAL 22
struct pci_dev { unsigned long start, flags; };
#define pci_resource_flags(dev, bar) ((dev)->flags)
#define pci_resource_start(dev, bar) ((dev)->start)
""")
    (linux / "err.h").write_text("""#ifndef TEST_LINUX_ERR_H
#define TEST_LINUX_ERR_H
#define ERR_PTR(error) ((void *)(long)(error))
#define PTR_ERR(ptr) ((long)(ptr))
#define IS_ERR(ptr) ((unsigned long)(ptr) >= (unsigned long)-4095)
#endif
""")
    # The outer Makefile actually recurses here for modules and clean; only
    # the inner invocation defines try-run, just like the production split.
    (kernel / "Makefile").write_text(""".PHONY: modules clean
modules:
\t$(MAKE) -f $(FIXTURES)/kbuild.mk srctree=$(CURDIR) fixture-build
clean:
\t$(MAKE) -f $(FIXTURES)/kbuild.mk srctree=$(CURDIR) fixture-clean
""")


def declarations(kernel, version, shapes):
    linux = kernel / "include/linux"
    major, minor = version
    (linux / "version.h").write_text(f"""#define KERNEL_VERSION(a,b,c) (((a)<<16)+((b)<<8)+(c))
#define LINUX_VERSION_CODE KERNEL_VERSION({major},{minor},0)
""")
    lines = ["#ifndef TEST_SERIAL_8250_H", "#define TEST_SERIAL_8250_H",
             "#define UPIO_MEM 2",
             "struct uart_port { unsigned int line, iotype, iobase, regshift;",
             "  unsigned long mapbase; void *membase; };",
             "struct uart_8250_port { struct uart_port port; };"]
    for i, (name, shape) in enumerate(zip(API, shapes)):
        if shape == "missing":
            continue
        kind = "struct uart_8250_port *" if shape == "pointer" else "int"
        signature = (f"{kind} serial8250_{name}(const struct uart_8250_port *);"
                     if i == 0 else f"void serial8250_{name}({kind});")
        lines.append(signature)
    lines.append("#endif")
    (linux / "serial_8250.h").write_text("\n".join(lines) + "\n")


def main(tmp):
    kernel = tmp / "kernel"
    module = tmp / "module"
    shutil.copytree(ROOT / "dkms", module)
    write_stubs(kernel)
    consumer = module / "consumer.o"
    core = module / "core.o"
    binary = module / "fixture"
    cc = shlex.split(CC)
    cflags = ["-std=gnu11", "-Wall", "-Wextra", "-Werror", "-nostdinc",
              f"-I{kernel / 'include'}"]
    common_make = ["make", "--no-print-directory", "-s", f"CC={CC}",
                   f"FIXTURES={FIXTURES}"]
    # Direct mock Kbuild (M=) and the actual outer DKMS-facing Makefile.
    direct = common_make + ["-C", kernel, f"M={module}", "modules"]
    outer = common_make + ["-C", module, f"KDIR={kernel}", "all"]

    for version in ((6, 8), (7, 4)):
        for shape in ("line", "pointer"):
            declarations(kernel, version, (shape,) * 4)
            expected = 1 if shape == "line" else 0
            # Reuse one module directory when switching headers; no clean is
            # required to re-evaluate the probe. Exercise both entry points.
            for build in (direct, outer):
                output = run(build)
                require(f"-DASPEED_DKMS_LINE_API={expected}" in output,
                        f"{version} {shape}: wrong probe result: {output}")
                imports = run(NM + ["-u", consumer])
                names = {line.split()[-1] for line in imports.splitlines() if line.strip()}
                require(("serial8250_get_port" in names) == bool(expected),
                        f"{version} {shape}: wrong accessor import: {imports}")
                run(cc + cflags + [f"-DFIXTURE_POINTER_API={1 - expected}",
                                  "-c", FIXTURES / "core.c", "-o", core])
                run(cc + [consumer, core, "-o", binary])
                run([binary])
            print(f"PASS {version[0]}.{version[1]} {shape}: direct/outer probe, "
                  "symbol imports and shim calls")

            if shape == "line":
                # Declarations still match; only the separate core definition
                # is absent. Require a specific linker error, not any failure.
                run(cc + cflags + ["-DFIXTURE_POINTER_API=0", "-DOMIT_ACCESSOR",
                                  "-c", FIXTURES / "core.c", "-o", core])
                binary.unlink()
                output = run(cc + [consumer, core, "-o", binary], failure="serial8250_get_port")
                require(re.search(r"undefined (?:reference|symbol)[^\n]*serial8250_get_port", output),
                        f"missing accessor did not produce the expected linker error: {output}")
                require(not binary.exists(), "unexpected linked binary")
                print(f"PASS {version[0]}.{version[1]} legacy missing accessor: stub link rejected")

        # Test every mixed permutation (not just changed register signature),
        # plus each missing declaration with either otherwise-uniform API.
        mixed = [s for s in itertools.product(("line", "pointer"), repeat=4)
                 if len(set(s)) > 1]
        missing = [tuple("missing" if i == j else shape for i in range(4))
                   for shape in ("line", "pointer") for j in range(4)]
        for shapes in mixed + missing:
            declarations(kernel, version, shapes)
            consumer.unlink(missing_ok=True)
            run(direct, failure=UNSUPPORTED)
            require(not consumer.exists(), f"{shapes}: compiled after failed probe")
        print(f"PASS {version[0]}.{version[1]}: {len(mixed)} mixed + {len(missing)} missing interfaces rejected")

    # A clean must work even with unsupported headers and a nonworking CC.
    # No try-run is defined in the mock clean pass. Leave a stale object to
    # establish that both clean entry points actually run.
    for clean in (["make", "-s", "-C", kernel, f"M={module}"],
                  ["make", "-s", "-C", module, f"KDIR={kernel}"]):
        consumer.touch()
        output = run(clean + [f"FIXTURES={FIXTURES}", "CC=false", "clean"])
        require("fixture clean" in output and not consumer.exists(), "clean did not run")
    print("PASS direct/outer clean with unusable compiler and mixed/missing API")

    # A missing probe define is a distinct failure, not a silent fallback.
    declarations(kernel, (7, 4), ("pointer",) * 4)
    run(cc + cflags + [f"-I{module}", "-c", FIXTURES / "consumer.c", "-o", consumer],
        failure="8250 port API probe was not run")
    print("PASS compatibility header rejects absent probe define")
    print("All stub regression tests passed (not real Kbuild/modpost or hardware).")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="aspeed-8250-") as directory:
        main(Path(directory))
