obj-m := 8250_aspeed_pci.o

# Probe in Kbuild (not the outer DKMS make or Kbuild's clean pass).
ifneq ($(origin try-run),undefined)
aspeed_assert_type = '_Static_assert(__builtin_types_compatible_p(typeof(&$(1))$(comma) $(2))$(comma) "8250 API");'
aspeed_probe = $(call try-run,\
	printf '%s\n' \
		$(call aspeed_assert_type,serial8250_register_8250_port,$(1) (*)(const struct uart_8250_port *)) \
		$(call aspeed_assert_type,serial8250_unregister_port,void (*)($(2))) \
		$(call aspeed_assert_type,serial8250_suspend_port,void (*)($(2))) \
		$(call aspeed_assert_type,serial8250_resume_port,void (*)($(2))) | \
	$(CC) $(NOSTDINC_FLAGS) $(LINUXINCLUDE) \
		-include $(srctree)/include/linux/compiler_types.h \
		$(KBUILD_CPPFLAGS) $(KBUILD_CFLAGS) $(KBUILD_CFLAGS_MODULE) $(CFLAGS_MODULE) \
		-DKBUILD_MODNAME='"8250_aspeed_pci"' \
		-include linux/serial_8250.h -x c -c -o "$$TMP" -,y,n)

ifeq ($(call aspeed_probe,struct uart_8250_port *,struct uart_8250_port *),y)
CFLAGS_8250_aspeed_pci.o += -DASPEED_DKMS_LINE_API=0
else ifeq ($(call aspeed_probe,int,int),y)
CFLAGS_8250_aspeed_pci.o += -DASPEED_DKMS_LINE_API=1
else
$(error Unsupported 8250 port API or unusable kernel build headers)
endif
endif

KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build

all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
