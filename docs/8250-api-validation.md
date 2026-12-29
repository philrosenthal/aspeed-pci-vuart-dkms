# Testing the 8250 port API detection

Linux 7.4 changed the 8250 core to identify ports by `struct uart_8250_port *`
instead of by line number. `dkms/Makefile` compiles a small probe against the
target kernel's headers to see which of the two it has, and
`dkms/8250_pcilib.h` adapts the driver to the older one. The kernel version is
not used, so new kernels need no change here, and neither does a distribution
kernel that has backported or reverted the change.

If a kernel has neither API in full, the build stops with "Unsupported 8250
port API or unusable kernel build headers".

## Tests

`dev/test-8250-api.py` runs the real Makefile probe and compatibility header
against synthetic headers. It needs only Python, make, a C compiler and nm:

```sh
python3 dev/test-8250-api.py
CC=clang python3 dev/test-8250-api.py
```

It covers both APIs with version numbers on either side of 7.4, rejects every
mixed or incomplete set of declarations, and checks the calls that the
compatibility header makes. CI runs it with GCC and Clang.

`dev/test-8250-modpost.sh` checks a real build against a fully built kernel
tree. The older API needs the kernel to export `serial8250_get_port()`, which
the headers alone cannot show:

```sh
make -C linux M="$PWD/dkms" modules
dev/test-8250-modpost.sh linux dkms
```

It finds out from the tree which API to expect. CI runs it on every kernel it
builds. Use a disposable tree that has been built in full: `modules_prepare`
is not enough, and the script changes `Module.symvers` for a moment.

Neither test runs the driver. Loading, traffic and suspend need the hardware.
