# vdfs-driver — Samsung VDFS4 kernel filesystem (modern port)

Linux kernel driver for **VDFS4** (*Vertically Deliberate File
System*), the filesystem Samsung uses for Tizen TV firmware volumes
(`platform.img` rootfs images). Built as an out-of-tree module
(`vdfs4.ko`, filesystem type `vdfs`) and mounted like any other
filesystem:

```sh
sudo insmod vdfs4.ko
sudo losetup -f --show /path/to/decrypted/platform.img   # e.g. /dev/loop0
sudo mount -t vdfs -o dncs /dev/loop0 /mnt/vdfs          # dncs: skip signature check
ls /mnt/vdfs/usr/bin/
```

This fork modernizes the driver for current kernels. It is the
kernel-space companion to the
[`vdfs-tools`](https://github.com/Twilight0/vdfs-tools) userspace
tools (`unpack.vdfs` copy-out extraction vs. this driver's live
mount; `tune.vdfs` decode-status ioctls talk to this module).

## Provenance

- **Samsung Electronics** — original VDFS4 driver (2.52-190403 in the
  HinTak lineage this fork started from; file headers retain the
  original copyright notices).
- **HinTak Leung** (`HinTak/vdfs-driver`) — restored the Samsung
  opensource driver and forward-ported it through kernel 5.11
  (`1ca65e9` in this repo's history is that tree).
- **hsand** (`hsand/vdfs4-linux`, driver 3.53-250821 from Samsung's
  `25_DTV_KantSU2e` OSS release) — rebased the driver onto a modern
  kernel: folio-based page cache, `fs_context` mount API, `mnt_idmap`,
  `dirty_folio` writeback wiring, plus fixes for a compressed-read
  chunk-page lock-ordering deadlock, a concurrent hash-mismatch
  corruption race, and a writeback NULL-deref.
- **This fork** rebases Twilight0's fork onto hsand's modernized
  sources (flat layout, see below) and adds the remaining fixes
  needed to build on **6.18** (see *Changes*).

## Supported kernels

- **Build-verified:** `6.18.66-x64v2-xanmod1` (headers:
  `linux-xanmod-lts-headers-bin-x64v2`), built with `LLVM=1`
  (clang 23). `modinfo vdfs4.ko` vermagic matches the running kernel.
- The hsand base targets the folio/`fs_context`/`mnt_idmap` era
  (roughly ≥ 6.5). Kernels ≤ 5.11 are **not** supported by this tree;
  use the pre-rebase history (`1ca65e9` and earlier) for those.

## Building

Prerequisites: kernel headers matching the running kernel
(`/lib/modules/$(uname -r)/build`), `make`, and — on kernels built
with clang (e.g. the xanmod binary kernel) — `clang`/`lld`
(`LLVM=1`): their kbuild flags (`-mretpoline-external-thunk`,
`-mstack-alignment=8`, …) are rejected by GCC, which is a property
of the *headers*, not of this driver.

```sh
make LLVM=1 modules       # clang-built kernels (this fork's test setup)
# or, on GCC-built kernels:
make modules
```

Produces `vdfs4.ko`. `make clean` removes build output.

### Installation

Manual:

```sh
sudo insmod vdfs4.ko
# or install persistently:
sudo cp vdfs4.ko /lib/modules/$(uname -r)/updates/
sudo depmod -a
sudo modprobe vdfs4
```

DKMS (rebuilds automatically on kernel updates; `dkms.conf` is in
this repo):

```sh
sudo dkms add .          # from a checkout of this repo, or
sudo dkms install vdfs4/3.53.3 -k $(uname -r)
```

Arch DKMS package: see `~/Projects/vdfs4-dkms` packaging notes in
the companion `vdfs-tools` fork ecosystem, or use the DKMS method
above. Note: the module is unsigned — if your kernel enforces
module signatures (secure locked-down boot), sign it with a MOK key
or disable enforcement; stock Arch/xanmod kernels accept unsigned
out-of-tree modules.

> Compiler/vermagic note: on the 6.18 xanmod kernel the vermagic
> string carries no compiler component, so a clang-23-built module
> loads fine. On kernels whose vermagic includes the compiler
> identity/version, build with the same compiler major version the
> kernel was built with.

## Usage

Mount options (see also `vdfs.txt`):

| Option | Meaning |
|--------|---------|
| `dncs` | Do not check signature (skip RSA verification of the volume) — **required** for volumes not signed with Samsung's private key, which includes decrypted firmware images. Can be combined with `ro` in this fork (upstream prohibited it in three places; removed — see Changes), so read-only inspection of a canonical image works in one step: `mount -t vdfs -o dncs,stripped,ro`. |
| `stripped` | Clamp the in-memory volume size to the device size instead of failing with `-EFBIG` when the on-disk volume is bigger than the device — needed for firmware MSD payloads whose trailing empty blocks were trimmed (e.g. a 1,415,577,600-byte volume in a 1,315,102,720-byte image). Combine with `dncs`: `mount -o dncs,stripped`. |
| `ro` | Read-only mount (without `dncs`) |
| `novercheck` | Mount without checking driver/on-disk layout versions |
| `btreecheck` | Run btree consistency check at mount |
| `debugcheck` | Log debug-area errors and exit without mounting |
| `tiny` / `tinysmall` | Enable tiny-file support |
| `stripped` | Don't compare superblock volume size with actual image size |
| `fmask=` / `dmask=` | Force file/directory modes for created nodes (octal) |
| `debug` | Enable debug output (`CONFIG_VDFS4_DEBUG`) |

Examples:

```sh
# Browse a decrypted firmware rootfs (mount a COPY if you might write)
cp decrypted/platform.img /tmp/platform-test.img
sudo losetup -f --show /tmp/platform-test.img      # -> /dev/loop0
sudo mount -t vdfs -o dncs /dev/loop0 /mnt/vdfs
ls /mnt/vdfs/usr/bin/SWUCoreTV
sudo umount /mnt/vdfs && sudo losetup -d /dev/loop0
sudo rmmod vdfs4
```

Authenticated/signed volumes additionally need Samsung's private key
for verification on the signing side; `dncs` skips verification on
the mount side only.

## Changes in this fork (vs. the ≤5.11 HinTak tree)

The tree was rebased wholesale onto hsand's modernized sources
(driver 3.53-250821), keeping this fork's flat root layout:
hsand's `linux/fs/vdfs4/` sources and `linux/include/{linux,crypto,trace}`
headers were vendored into the root and `include/`, the Makefile's
trace-header include path adjusted (`-I$(src)/include`), and the
userspace-tools target dropped (tools live in the sibling repo).
On top of hsand's base, two fixes were needed for 6.18:

- **`inode.c` — const-correct `d_name`.** `add_hlink_record()`
  took `struct qstr *name`; `dentry->d_name` is
  `const struct qstr` on modern kernels and the kernel build treats
  discarding qualifiers as an error. The parameter is now
  `const struct qstr *` (the function only reads `name`/`len`).
- **`xattr.c` — `posix_acl_to_xattr()` API change.** The allocating
  form (`void *posix_acl_to_xattr(ns, acl, &size, gfp)`) was replaced
  in 6.18 by a caller-buffer form
  (`int posix_acl_to_xattr(ns, acl, buffer, size)`). Both call sites
  (`vdfs4_set_acl`, `vdfs4_get_acl_xattr`) now size with
  `posix_acl_xattr_size()`, allocate with `kmalloc()`, and handle the
  int return (`<0` error, otherwise byte count) — taking care to
  release the `posix_acl` only after conversion.

- **`super.c` — fs_context parameter spec (`dncs` via `mount(8)`).**
  The driver registered only `.parse_monolithic`, so the modern
  `fsconfig()` mount path rejected every option (`mount: fsconfig()
  failed: vdfs: Unknown parameter 'dncs'`) before the legacy parser
  ever ran; only the legacy `mount(2)` syscall path worked. Added a
  `fs_parameter_spec` (`dncs`, `reformat`, `count`, `fmask`,
  `dmask`) and `.parse_param` that validates via `fs_parse()` and
  appends the equivalent legacy token to the raw options string, so
  `vdfs4_parse_options()` remains the single validation point.
- **`stripped` mount option implemented.** Decrypted firmware MSD
  payloads are stripped images: the superblock volume (345,600
  blocks) is larger than the image file (321,070 blocks) because
  trailing empty blocks were trimmed for the eMMC partition.
  `vdfs4_check_resize_volume()` rejected these with `-EFBIG`
  (`fsconfig() failed: File too large`). The `stripped` option
  documented in `vdfs.txt` did not exist in this driver generation;
  it is now implemented end-to-end (mount-option bit, legacy token,
  fsconfig spec) and clamps the in-memory volume size to the device
  instead of failing. Mount such images with `-o dncs,stripped`.
- **`dncs` + read-only allowed.** Upstream prohibited combining
  `dncs` with read-only in three places (mount-option parser,
  superblock auth check, remount path), forcing read-write mounts
  (with on-disk mount-counter writeback) even for pure inspection.
  Since `dncs` already waives signature verification, read-only
  state adds no trust assumption; all three prohibitions are
  removed in this fork so `mount -o dncs,stripped,ro` directly
  mounts canonical firmware images read-only.

Inherited from hsand's port (present in the base sources): folio
page-cache conversion (incl. `dirty_folio` writeback), `fs_context`
mount API, `mnt_idmap` plumbing in inode ops, compressed-chunk
lock-ordering deadlock fixes, concurrent hash-mismatch corruption
fix, and the `crypto_wrapper` linkage for out-of-tree builds.

## Testing status

- ✅ **Build-verified** on 6.18.66-x64v2-xanmod1 headers with
  `LLVM=1` (clang 23): `vdfs4.ko` links, `modinfo` vermagic matches
  the running kernel exactly.
- ⚠️ **Not insmod/mount-tested in the build environment** (needs
  root). Test with the `insmod` + loop-mount commands above on a
  *copy* of a firmware image; report issues against the exact
  kernel/header versions used.
- The write path inherits Samsung's implementation; upstream
  (hsand) notes authenticated/signed volume handling needs
  Samsung's private key, and synthetic-image testing was their
  validation basis.

## Repository layout

```
*.c / *.h        driver sources (flat, as in the original fork)
include/linux/   vdfs_trace.h (tracepoint plumbing headers)
include/crypto/  crypto_wrapper.h (out-of-tree crypto helpers)
include/trace/   tracepoint definitions (early.h, events/vdfs4.h)
Makefile         out-of-tree build (make modules; LLVM=1 where needed)
Kconfig          in-tree integration if you build your own kernel
dkms.conf        DKMS packaging (module vdfs4, version 3.53)
vdfs.txt         upstream VDFS4 on-disk layout documentation
LICENSE          GPLv2 text
README.md        this file
```

## License

GPL-2.0 (see `LICENSE` and per-file headers). Copyrights remain
with Samsung Electronics, Inc. (original driver), Hin-Tak Leung
(compat forward-ports), and hsand (modern kernel port).
