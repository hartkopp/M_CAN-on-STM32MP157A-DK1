#!/bin/sh
# Fill the mounted rootfs partition of an SD card for one board
# Run it in the project directory as user root:
#   usage: ./fill-rootfs.sh <mountpoint> <hostname> [kernel-<ver>.tar.gz]
#   e.g.   ./fill-rootfs.sh mnt stm1
set -e
PROJ=$(pwd)
MNT=$1
HOST=$2
KTAR=${3:-$(ls -t "$PROJ"/out/kernel-*.tar.gz 2>/dev/null | head -n 1)}
ROOTFS=$PROJ/rootfs
# the SD card is the only MMC device on the DK1 (sdmmc1) -> always mmcblk0
ROOTDEV=/dev/mmcblk0p4

die() { echo "fill-rootfs: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"
[ -d "$MNT" ] && [ -n "$HOST" ] || die "usage: fill-rootfs.sh <mountpoint> <hostname> [kernel.tar.gz]"
mountpoint -q "$MNT" || die "$MNT is not mounted"
[ -f "$KTAR" ] || die "no kernel archive found in $PROJ/out - run me in the project directory"
[ -x "$ROOTFS/root/stage2.sh" ] || die "no rootfs in $ROOTFS - run mk-rootfs.sh first"

echo "target:   $MNT"
echo "hostname: $HOST"
echo "kernel:   $KTAR"

echo "copying rootfs ..."
cp -a "$ROOTFS"/. "$MNT"/
tar -C "$MNT" --keep-directory-symlink -xzf "$KTAR"

echo "$HOST" > "$MNT/etc/hostname"
cat > "$MNT/etc/hosts" <<EOF
127.0.0.1	localhost
127.0.1.1	$HOST
::1		localhost ip6-localhost ip6-loopback
EOF

echo "$ROOTDEV / ext4 defaults,noatime 0 1" > "$MNT/etc/fstab"

ARGS="root=$ROOTDEV rootwait console=ttySTM0,115200"
mkdir -p "$MNT/boot/extlinux"
cat > "$MNT/boot/extlinux/extlinux.conf" <<EOF
# U-Boot boot menu for STM32MP157A-DK1 ($HOST)
menu title STM32MP157A-DK1 $HOST
timeout 50
default setup

label new
	kernel /boot/zImage
	fdt /boot/stm32mp157a-dk1.dtb
	append $ARGS ro

label old
	kernel /boot/zImage.old
	fdt /boot/stm32mp157a-dk1.dtb.old
	append $ARGS ro

label setup
	kernel /boot/zImage
	fdt /boot/stm32mp157a-dk1.dtb
	append $ARGS rw init=/bin/sh
EOF

sync
echo
echo "rootfs for $HOST is ready - now unmount $MNT"
