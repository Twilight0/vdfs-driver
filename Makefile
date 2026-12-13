#
# Makefile for the linux vdfs4-filesystem routines.
#
# Layout note (this fork): driver sources are flat at the repository
# root; the extra headers the driver needs that are not part of the
# kernel's installed header set (tracepoints, crypto_wrapper) live
# under include/ and are found via -I$(src)/include below. Based on
# hsand/vdfs4-linux linux/fs/vdfs4/Makefile (3.53-250821), adjusted
# for the flat layout and with the userspace-tools target removed
# (tools live in the sibling vdfs-tools repository).
#

####################################################################
# VDFS Version Definition(MAJ.MIN-DATE)
#-------------------------------------------------------------------
MAJ_VER=3
MIN_VER=53
DATE=250821	#YYMMDD
#-------------------------------------------------------------------
VERSION="$(strip $(MAJ_VER)).$(strip $(MIN_VER))-$(strip $(DATE))"
####################################################################

ifndef KBUILD_MODULES
# out-of-tree invocation
KSRC = /lib/modules/$(shell uname -r)/build

modules clean:
	$(MAKE) -C "${KSRC}" M="${PWD}" $@
endif

ifneq ($(KBUILD_EXTMOD),)
# building as external module
CONFIG_VDFS4_FS = m
CONFIG_VDFS4_DEBUG = y
CONFIG_VDFS4_AUTHENTICATION = y
CONFIG_VDFS4_ALLOW_LEGACY_SIGN = y
ccflags-y += -DCONFIG_VDFS4_MODULE=1
ccflags-y += -DCONFIG_VDFS4_DEBUG=1
ccflags-y += -DCONFIG_VDFS4_META_SANITY_CHECK=1
ccflags-y += -DCONFIG_VDFS4_POSIX_ACL=1
ccflags-y += -DCONFIG_VDFS4_DECRYPT_SUPPORT=1
ccflags-y += -DCONFIG_VDFS4_AUTHENTICATION=1
ccflags-y += -DCONFIG_VDFS4_ALLOW_LEGACY_SIGN=1
#ccflags-y += -CONFIG_VDFS4_HW_DECOMPRESS_SUPPORT=1
# Out-of-tree build: provide our own copies of the tracepoint headers
# (<trace/events/vdfs4.h>, <linux/vdfs_trace.h>) and
# <crypto/crypto_wrapper.h> since they don't exist in the target
# kernel's installed header set.
ccflags-y += -I$(src)/include
endif

ifdef VDFS4_NO_WARN
EXTRA_CFLAGS+=-Werror
endif

obj-$(CONFIG_VDFS4_FS) += vdfs4.o

vdfs4-y	:= btree.o bnode.o cattree.o file.o inode.o \
		   options.o super.o fsm.o ioctl.o \
		   extents.o snapshot.o orphan.o data.o \
		   cattree-helper.o xattr.o \
		   decompress.o authentication.o \
		   debug.o

# crypto_wrapper provides the RSA/hash helpers authentication.c calls into;
# upstream it lives in kernel/crypto, out-of-tree it has to be linked into
# the module itself since the host kernel doesn't build it in.
vdfs4-$(CONFIG_VDFS4_AUTHENTICATION) += crypto_wrapper.o

vdfs4-$(CONFIG_VDFS4_TRACE) += vdfs_trace.o
vdfs4-$(CONFIG_VDFS4_DECOMP_TRACE) += decomp_trace.o
vdfs4-$(CONFIG_VDFS4_LOCK_TRACE) += lock_trace.o
vdfs4-$(CONFIG_VDFS4_IOWAIT_DEBUGGER) += iowait_debugger.o

ifdef CONFIG_VDFS4_DEBUG
obj-$(CONFIG_KUNIT)			+= kunit-test.o
endif

CFLAGS_super.o				+= -DVDFS4_VERSION=\"$(VERSION)\"
CFLAGS_decompress.o			+= -DVDFS4_VERSION=\"$(VERSION)\"

# Extra configs
EXTRA_CFLAGS				+= -DVDFS4_LOG_SEPARATE
