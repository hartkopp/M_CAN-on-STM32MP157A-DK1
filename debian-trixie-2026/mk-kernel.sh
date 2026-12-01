#!/bin/sh
# Build the STM32MP157A-DK1 kernel and pack an update archive.
# Run it in the project directory as normal user:
#   ./mk-kernel.sh          build + pack
#   ./mk-kernel.sh config   only (re)create build/linux/.config
#
# The .config is created from multi_v7_defconfig + the config fragments
# stm-slim.config, stm-can.config and (if it exists) stm-local.config.
set -e
PROJ=$(pwd)
SRC=$PROJ/linux
O=$PROJ/build/linux
DTB=stm32mp157a-dk1.dtb
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-

die() { echo "mk-kernel: $*" >&2; exit 1; }
[ -f "$SRC/Makefile" ] || die "no kernel source in $SRC - run me in the project directory"
[ -f "$PROJ/stm-slim.config" ] && [ -f "$PROJ/stm-can.config" ] ||
	die "stm-slim.config/stm-can.config missing in $PROJ"

if [ ! -f "$O/.config" ] || [ "$1" = config ]; then
	FRAGMENTS="$PROJ/stm-slim.config $PROJ/stm-can.config"
	[ -f "$PROJ/stm-local.config" ] && FRAGMENTS="$FRAGMENTS $PROJ/stm-local.config"
	mkdir -p "$O"
	make -C "$SRC" O="$O" multi_v7_defconfig
	"$SRC"/scripts/kconfig/merge_config.sh -m -O "$O" "$O/.config" $FRAGMENTS
	make -C "$SRC" O="$O" olddefconfig
	[ "$1" = config ] && exit 0
fi

make -C "$SRC" O="$O" -j"$(nproc)" zImage dtbs modules

KVER=$(cat "$O/include/config/kernel.release")
STAGE=$PROJ/build/stage
rm -rf "$STAGE"
mkdir -p "$STAGE/boot"
make -C "$SRC" O="$O" INSTALL_MOD_PATH="$STAGE" INSTALL_MOD_STRIP=1 modules_install
# Debian uses merged /usr: put modules into usr/lib/modules
mkdir -p "$STAGE/usr"
mv "$STAGE/lib" "$STAGE/usr/lib"
rm -f "$STAGE/usr/lib/modules/$KVER/build" "$STAGE/usr/lib/modules/$KVER/source"
cp "$O/arch/arm/boot/zImage" "$STAGE/boot/zImage"
cp "$O/arch/arm/boot/dts/st/$DTB" "$STAGE/boot/$DTB"
cp "$O/.config" "$STAGE/boot/config-$KVER"
cp "$O/System.map" "$STAGE/boot/System.map-$KVER"

mkdir -p "$PROJ/out"
TAR=out/kernel-$KVER.tar.gz
tar -C "$STAGE" --owner=0 --group=0 -czf "$PROJ/$TAR" boot usr
echo
echo "Kernel $KVER -> $TAR ($(du -h "$PROJ/$TAR" | cut -f1))"
