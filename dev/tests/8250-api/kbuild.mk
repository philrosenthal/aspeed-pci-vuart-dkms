# SPDX-License-Identifier: GPL-2.0
# Minimal Kbuild stand-in: exercise the actual module Makefile's try-run probe.
# This is NOT kernel Kbuild or modpost.
comma := ,
NOSTDINC_FLAGS := -nostdinc
LINUXINCLUDE := -I$(srctree)/include
KBUILD_CFLAGS := -std=gnu11 -Wall -Wextra -Werror

# Kbuild's clean pass does not define try-run.
ifneq ($(MAKECMDGOALS),fixture-clean)
try-run = $(shell TMP=$$(mktemp '$(srctree)/probe.XXXXXX') || exit 1; \
	trap 'rm -f "$$TMP"' EXIT; \
	if ($(1)) >/dev/null 2>&1; then echo '$(2)'; else echo '$(3)'; fi)
endif

include $(M)/Makefile

.PHONY: fixture-build fixture-clean
fixture-build:
	@echo 'fixture flags: $(CFLAGS_8250_aspeed_pci.o)'
	$(CC) $(NOSTDINC_FLAGS) $(LINUXINCLUDE) $(KBUILD_CFLAGS) \
		$(CFLAGS_8250_aspeed_pci.o) -I$(M) -c $(FIXTURES)/consumer.c \
		-o $(M)/consumer.o

fixture-clean:
	@test -z '$(CFLAGS_8250_aspeed_pci.o)'
	rm -f $(M)/consumer.o
	@echo 'fixture clean'
