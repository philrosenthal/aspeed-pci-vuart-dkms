# 8250 API compatibility validation (PR #2)

[PR #2](https://github.com/philrosenthal/aspeed-pci-vuart-dkms/pull/2)
replaces only the 8250 port API's version guard with a declaration probe.
The separate 6.19 PCI setup guard, driver, package version and DKMS
configuration are unchanged. No shipping distribution with a mismatched API
has been established; the mismatches below are intentional test fixtures.

## Historical results: PR head `65734c7b`

Both runs below report success for head
`65734c7bff6ea9168a9ea9d2f18f7846e366379e` (PR merge-test checkout
`edf71c6c5c7f81e41ff5fff1d4e6f438cfb1b625`, December 17, 2026).
These are results for the original two-file PR, **not** a run of the
follow-up regression-test patch.

- [x] [Compat run 49979290118](https://github.com/philrosenthal/aspeed-pci-vuart-dkms/actions/runs/49979290118): all seven fully built upstream trees passed: v6.8, v6.12, v6.17, v6.19, v7.0, v7.3 and v7.4-rc6. Each built the module against `Module.symvers` with the existing `W=1` warning/error log gate.
- [x] [CI run 49979290040](https://github.com/philrosenthal/aspeed-pci-vuart-dkms/actions/runs/49979290040): mainline (7.4.0-rc7), linux-next (7.4.0-rc7), latest-release (v7.3) built the module. Linux-next is advisory (`continue-on-error`), but this job actually succeeded.
- [x] Same CI run: five DKMS jobs actually built (job logs reported `built for`, not the permitted rc=77 skip):

  | Job | Kernel release |
  | --- | --- |
  | debian-13 | 6.12.122+deb13-amd64 |
  | proxmox-9 | 7.0.14-34-pve |
  | ubuntu-24.04 | 6.8.0-155-generic |
  | ubuntu-24.04-hwe | 7.0.0-44-generic |
  | ubuntu-26.04 | 7.0.0-48-generic |

- [x] Same CI run: shellcheck passed for the then-existing scripts. This does not establish that newly added scripts have passed shellcheck.

That is 15 successful build jobs plus shellcheck. The full-kernel workflow
uses real modpost and rejects module-build warnings/errors; the DKMS jobs
establish package build success, not a separate `W=1` or symbol-import audit.
The original PR's checked isolated validation claims are reported in its
body; their exact temporary harness was not committed.

## Persistent stub regression suite

Run from the repository root (no root privileges, network or kernel tree):

```sh
python3 dev/test-8250-api.py
CC=clang python3 dev/test-8250-api.py
```

CI runs both compilers on every ordinary CI invocation. The suite includes
the actual `dkms/Makefile` in a small GNU make Kbuild stand-in, compiles its
actual four-declaration probe with the chosen compiler, and compiles a C
consumer of the actual `dkms/8250_pcilib.h`. The expected API is independent
of the generated version header. The stub core is a separate translation
unit; `nm -u` checks the consumer's real undefined symbols before linking.

| Synthetic target | Declarations | Required result |
| --- | --- | --- |
| 6.8 | All legacy | `ASPEED_DKMS_LINE_API=1`, accessor import, link/run |
| 6.8 | All pointer (backport direction) | `=0`, no accessor import, link/run with no accessor definition |
| 7.4 | All legacy (retained/reverted direction) | `=1`, accessor import, link/run |
| 7.4 | All pointer | `=0`, no accessor import, link/run with no accessor definition |
| Both | All 14 mixed line/pointer combinations | Explicit unsupported-API error before consumer compile |
| Both | Each one of four declarations omitted from either uniform API | Explicit unsupported-API error before consumer compile |
| Both | Complete legacy API, accessor definition omitted | Probe accepts declarations; linker rejects undefined accessor |

Positive cases exercise both direct mock Kbuild and outer DKMS-facing
Makefile entry points in the same module directory, changing targets without
cleaning between cases. The C consumer checks line zero, a nonzero line,
negative errno to ERR_PTR, core-owned identity (not the stack template),
no legacy accessor on failure/native path, PM calls and reverse unregistration
against the stub core. These are **shim semantics**, not execution of the
ASPEED driver's actual probe, error unwind, or PM callbacks. Direct and outer
mock clean succeed with invalid headers and `CC=false`; compilation without
the probe define explicitly fails.

- [x] Follow-up suite passed locally with GCC 14.2.0 / GNU make 4.4.1: 4 positive combinations across both entry points, 28 mixed and 16 missing-declaration rejections, 2 missing-accessor link rejections, clean and missing-probe checks.
- [ ] Re-run the follow-up CI matrix (GCC and Clang), including shellcheck for the new script.

## Real-kernel coverage with this follow-up

The existing full build and distro matrices remain in place. Do not replace
full builds with `modules_prepare` or `KBUILD_MODPOST_WARN=1` (the local
`dev/build-matrix.sh` is only a compile smoke test). The normal full-kernel
module step retains `W=1`, the `.ko` check and warning/error gate, and now
uses `pipefail` and an empty `KBUILD_MODPOST_WARN` so failed modpost cannot be
masked by `tee` or downgraded to a warning.

The pinned v6.8 and v7.4-rc6 Compat jobs additionally run:

```sh
# After successful full kernel and external module builds, in disposable trees:
dev/test-8250-modpost.sh linux dkms line     # v6.8
dev/test-8250-modpost.sh linux dkms pointer # v7.4-rc6
```

The v6.8 test checks the normal module imports the accessor and the full
kernel exports it, then removes precisely that symbol from a disposable
`Module.symvers` while keeping the legacy declarations intact. A fresh M=
build must fail with the real modpost `serial8250_get_port` undefined-symbol
error (and produce no `.ko`); the original symbol table is restored even on
an expected or unexpected failure. Do not run the destructive fixture against
installed headers or a concurrently used tree. The v7.4-rc6 test checks the
native `.ko` does not import the accessor and the kernel does not export it.
These are *additional* gates, not permission to suppress real modpost errors.

- [ ] Re-run all seven versioned full kernel builds, mainline, linux-next, latest-release and the five DKMS jobs on the follow-up patch.
- [x] Local shell syntax and mocked orchestration checks for the symbol-test script: expected diagnostic accepted, unrelated failure and unexpected success rejected, original export table restored in each case. This is not a modpost run.
- [ ] Verify both new pinned real-kernel symbol tests pass (not run locally; this environment has no prepared kernel tree).
- [ ] Build against an actual older prepared tree carrying the complete pointer API backport and removed export; inspect the real module's `nm -u` and `Module.symvers`. The synthetic 6.8 pointer fixture is not this real-tree test.
- [ ] Build a newer real tree retaining/reverting to the legacy API, and check a real partial conversion is rejected. Synthetic declarations cover the selection logic, not a vendor backport's complete kernel integration.
- [x] Real Debian, Proxmox and Ubuntu header packages through DKMS on the original PR, as recorded above.
- [ ] Direct Kbuild against those distribution headers, GCC/Clang where applicable, repeated target switches and clean with real Kbuild/DKMS, and inspect actual module imports and exports. Mock clean/switch and stub `nm` checks do not close this item.

## Hardware validation (still outstanding)

- [ ] Test both VUARTs on ASPEED, including line zero where possible.
- [ ] Fail the second actual registration and verify driver unwind; repeat bind/unbind and module load/unload, checking core port reuse and lifetime.
- [ ] Suspend/resume with traffic; check MSI and polling as applicable.
- [ ] Inspect kernel logs and use KASAN/lockdep where practical.

Neither successful compilation/linking nor simulated stub calls establish
runtime port ownership, interrupt behavior or PM correctness on hardware.
The follow-up adds regression coverage; it does not release, push or merge
PR #2. Keep the unresolved checks explicit in the PR's validation plan.
