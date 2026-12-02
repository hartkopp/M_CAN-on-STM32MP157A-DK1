# M_CAN on STM32MP157A-DK1 - Debian Trixie with a mainline kernel (2026)

This guide sets up the STM32MP157A-DK1 with

* **Debian 13 "trixie"** (armhf) - or Debian testing *forky* (tested as well),
  see [below](#debian-forky)
* a current **mainline Linux kernel** (tested with 7.4-rc5) with both M_CAN
  controllers routed to the CN2 connector (`can0`, `can1`)
* mainline **U-Boot** (tested with v2026.10)

The result is a slim system with serial console, ethernet (DHCP), ssh, the CAN
tools and a native build environment - no graphics, no sound, no wireless.

The hardware setup (transceivers on CN2) is described in the [README](README.md).
All files referenced here are in [debian-trixie-2026](/debian-trixie-2026).

## Contents

* [Overview](#overview)
* [Board connections](#board-connections)
* [Host setup](#host-setup)
* [U-Boot](#u-boot)
* [Kernel](#kernel)
* [Debian root filesystem (as user root)](#debian-root-filesystem-as-user-root)
* [SD card (as user root)](#sd-card-as-user-root)
* [First boot](#first-boot)
* [Using CAN](#using-can)
* [Kernel updates](#kernel-updates)
* [Following mainline and keeping your own config](#following-mainline-and-keeping-your-own-config)
* [Variants](#variants)
* [Troubleshooting](#troubleshooting)

## Overview

### Boot chain

```
Boot ROM -> U-Boot SPL (fsbl1/fsbl2) -> U-Boot (ssbl) -> extlinux.conf -> Linux
```

U-Boot is built in the *basic boot* mode (`stm32mp15_basic_defconfig`): the
U-Boot SPL initializes the DDR memory and the PMIC and U-Boot provides PSCI.
TF-A and OP-TEE are **not** needed. Therefore Linux uses the normal
`stm32mp157a-dk1.dtb` (not the `-scmi` variant, which requires OP-TEE).

### SD card layout

| Partition | Name     | Sectors      | Content                                  |
| --------- | -------- | ------------ | ---------------------------------------- |
| 1         | `fsbl1`  | 34 - 545     | `u-boot-spl.stm32`                       |
| 2         | `fsbl2`  | 546 - 1057   | `u-boot-spl.stm32` (backup copy)         |
| 3         | `ssbl`   | 1058 - 5153  | `u-boot.img`                             |
| 4         | `rootfs` | 8192 - end   | ext4: Debian incl. `/boot` (bootable flag) |

The SD card is the only MMC device on the DK1, so it is always `mmcblk0` and
the root filesystem is `/dev/mmcblk0p4` - no UUIDs and no initramfs needed.

### Debian without emulation

The Debian root filesystem is created with `debootstrap --foreign` in two stages,
so no qemu is needed on the host:

1. **On the host:** download and unpack the armhf packages (`mk-rootfs.sh`)
2. **On the board:** configure the packages natively at the first boot (`stage2.sh`)

### Division of work

Everything that writes to the SD card device (partitioning, `dd`, `mkfs`) is
done **by hand**, so you see every step. The scripts only create files:

| Script           | Runs on | Purpose |
| ---------------- | ------- | ------- |
| `mk-kernel.sh`   | host (normal user) | build the kernel, pack an update archive |
| `mk-rootfs.sh`   | host (user root) | debootstrap stage 1 + static configuration |
| `fill-rootfs.sh` | host (user root) | copy rootfs + kernel to the mounted SD card partition |
| `stage2.sh`      | board (first boot) | debootstrap stage 2, users, passwords, services |
| `kinstall`       | board (user root) | install a kernel update archive (keeps a fallback) |

### Project directory

Everything lives in one project directory on the host, e.g. `~/stm157`
(the name is up to you):

```
~/stm157/
├── M_CAN-on-STM32MP157A-DK1/   this repository
├── linux/                      mainline kernel (git)
├── u-boot/                     U-Boot (git)
├── build/                      build directories (linux, u-boot, stage)
├── out/                        results: u-boot-spl.stm32, u-boot.img, kernel-<version>.tar.gz
├── rootfs/                     Debian rootfs (stage 1), owned by root
├── mnt/                        mount point for the SD card
├── mk-kernel.sh  mk-rootfs.sh  fill-rootfs.sh  kinstall
└── stm-slim.config  stm-can.config  [stm-local.config]
```

**All commands in this guide are run in the project directory** - as normal
user and as root. The scripts are called as `./mk-kernel.sh` etc., work on the
current directory and stop with an error if they are started somewhere else.

## Board connections

| Connector | Function |
| --------- | -------- |
| **CN11** micro USB "ST-LINK" | serial console (UART4, `ttySTM0`) - appears as `/dev/ttyACM0` on the host |
| **CN6** USB-C "PWR"          | power supply - use a **5V / 3A** supply (U-Boot warns about 500mA supplies) |
| **CN3** RJ45                 | gigabit ethernet (`end0` in Linux) |
| **CN2** GPIO header          | CAN transceivers, see [README](README.md) |

The USB-C OTG port (CN7) is not needed.

Serial console on the host (115200 8N1). In minicom set *Hardware Flow Control*
to *No* (`Ctrl-A O` -> *Serial port setup*), otherwise you can't type:

```bash
minicom -D /dev/ttyACM0 -b 115200
```

Your user needs to be a member of the `dialout` group to access `/dev/ttyACM0`.

## Host setup

The host is a Debian (trixie or newer) x86 PC. Install the tools (as user root,
see below):

```bash
apt install build-essential git bc bison flex libssl-dev libelf-dev cpio kmod gcc-arm-linux-gnueabihf device-tree-compiler swig python3-dev python3-setuptools python3-pyelftools libgnutls28-dev uuid-dev gdisk e2fsprogs debootstrap minicom
```

### Root commands: with or without sudo

The sections marked **(as user root)** need root - everything else is done as
your normal user. Start a root shell either with sudo or with `su` and change
to the project directory (replace `<user>` with your user name):

```bash
sudo -i         # with sudo
su -            # without sudo (root password)
```
```bash
cd /home/<user>/stm157
```

Use `su -` (with the dash), otherwise `/usr/sbin` is not in the `PATH`.

### Get the files

```bash
mkdir ~/stm157 && cd ~/stm157
```
```bash
mkdir build out mnt
```
```bash
git clone https://github.com/hartkopp/M_CAN-on-STM32MP157A-DK1.git
```
```bash
cp M_CAN-on-STM32MP157A-DK1/debian-trixie-2026/* .
```

The copies in the project directory are *your* working files: edit the config
fragments there. A later `git pull` in the repository does not overwrite them.

## U-Boot

```bash
git clone --depth 1 -b v2026.10 https://git.u-boot-project.org/u-boot/u-boot.git
```
```bash
make -C u-boot O=$PWD/build/u-boot CROSS_COMPILE=arm-linux-gnueabihf- stm32mp15_basic_defconfig
```
```bash
make -C u-boot O=$PWD/build/u-boot CROSS_COMPILE=arm-linux-gnueabihf- DEVICE_TREE=st/stm32mp157a-dk1 -j$(nproc) all
```
```bash
cp build/u-boot/u-boot-spl.stm32 build/u-boot/u-boot.img out/
```

(`make -C u-boot` builds in the `u-boot` directory, `O=$PWD/build/u-boot` puts
the build results into `build/u-boot` of the project directory.)

`u-boot-spl.stm32` is about 150 KB and `u-boot.img` about 1.2 MB.

`--depth 1` only downloads the tagged release without the git history - enough
to build it. For a newer U-Boot release simply clone the new tag again.

## Kernel

### Get the kernel

The kernel source goes into the directory `linux` of the project directory.
Choose one of three ways:

| Variant | Download | Git history | Good for |
| ------- | -------- | ----------- | -------- |
| 1. shallow clone (`--depth 1`) | small (a few hundred MB) | only the latest commit | just building the kernel |
| 2. full clone | large (several GB) | complete | kernel development |
| 3. worktree of an existing Linux tree | nothing | complete (shared) | you already have a Linux git tree |

All three use a **local branch**, here called `dk1-can`, for your own changes:
the mainline branch stays untouched, `dk1-can` holds the device tree patch and
later your own commits. When you update to a newer mainline, `git rebase` moves
all commits of `dk1-can` on top of it (see
[Following mainline](#following-mainline-and-keeping-your-own-config)).

**Variant 1: shallow clone**

```bash
git clone --depth 1 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git
```

* `git fetch origin && git rebase origin/master` work as usual to follow mainline.
* `git log`, `git blame` and `git bisect` stop at the first fetched commit -
  you can't look up older commits (e.g. for `Fixes:` tags).
* Without the release tags the kernel version has no commit count:
  `7.4.0-rc5-g<hash>` instead of `7.4.0-rc5-00001-g<hash>` (still unique).
* Convert it into a full clone later with `git -C linux fetch --unshallow`.

**Variant 2: full clone**

```bash
git clone https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git
```

* The complete history - everything works, but the download is large.

For variant 1 and 2 create the local branch `dk1-can` and switch to it:

```bash
cd linux
```
```bash
git switch -c dk1-can
```
```bash
cd ..
```

**Variant 3: worktree of an existing Linux tree**

If you already have a Linux git tree (e.g. `~/linux`), add a second working
directory to it. It shares the git objects with the existing tree - nothing is
downloaded and the history is complete. The command also creates the branch
`dk1-can` from mainline (use the name of the mainline branch in your tree, e.g.
`origin/master`, and fetch it before):

```bash
git -C ~/linux fetch origin
```
```bash
git -C ~/linux worktree add -b dk1-can $PWD/linux origin/master
```

* The branch `dk1-can` is part of your existing tree and visible there
  (`git -C ~/linux worktree list`).
* Before deleting the project directory remove the worktree with
  `git -C ~/linux worktree remove $PWD/linux` (or run
  `git -C ~/linux worktree prune` afterwards).

### Apply the device tree patches

Apply the two patches as first commits on `dk1-can` and go back to the project
directory:

```bash
cd linux
```
```bash
git am ../0001-ARM-dts-stm32-stm32mp157a-dk1-enable-both-M_CAN-cont.patch ../0002-ARM-dts-stm32-stm32mp157a-dk1-use-HSE-as-FDCAN-kerne.patch
```
```bash
cd ..
```

`git -C linux log --oneline -3` shows the patches on top of the mainline commit.

* **0001** enables `m_can1` (PA12/PA11, existing group `m_can1_pins_b`) and
  `m_can2` with a new pin group `m_can2_pins_b` (PB13/PB12) in
  `stm32mp157a-dk1.dts`. The existing mainline group `m_can2_pins_a` uses PB5
  as CAN2_RX, which is not available on CN2.
* **0002** switches the FDCAN kernel clock from PLL4R (74.25 MHz, set by
  U-Boot) to the 24 MHz HSE oscillator. With 74.25 MHz the usual bitrates are
  not exact (500 kbit/s becomes 498322 bit/s), with 24 MHz 125/250/500 kbit/s
  and 1/2/4 Mbit/s are exact. The `-scmi` device tree keeps the default clock.

### Configuration

The kernel configuration is `multi_v7_defconfig` plus three config fragments,
merged in this order by `mk-kernel.sh`:

| Fragment | Content |
| -------- | ------- |
| `stm-slim.config`  | removes everything the board doesn't need: all ARM platforms except STM32MP157, graphics (DRM/FB), media, HDMI-CEC, sound, backlight, touchscreen/mouse, wireless/BT/NFC, EFI, SCMI, TEE, TPM, network filesystems (NFS), PCI, ATA, MTD, IIO, staging, USB gadget, DSA, and the ethernet, PHY, PMIC, regulator, RTC, serial, I2C/SPI, MMC, USB, GPIO and DMA drivers of other boards, debug info. Adds ext4 ACLs (needed by systemd-journald). |
| `stm-can.config`   | the CAN setup, see below |
| `stm-local.config` | optional: your own additions (not part of this repository) |

The slim configuration reduces `multi_v7_defconfig` from ~3000 built-in options
and ~1000 modules to ~1050 built-in options and ~100 modules (most of them CAN,
traffic control and crypto). Everything the DK1 needs stays: SD card, ethernet
(DWMAC + RTL8211F PHY), serial console, STPMIC1 (regulators, power button,
watchdog), clocks, pinctrl, I2C, SPI, DMA, RTC, watchdog, RNG, thermal, LEDs,
USB host (EHCI/OHCI/DWC2, onboard hub, STUSB1600 USB-C) with USB storage,
ext4 and vfat.

`stm-can.config` builds everything CAN related as modules (to try out
modules separately):

| Area | Options |
| ---- | ------- |
| network layer | `CAN`, `CAN_RAW`, `CAN_BCM`, `CAN_GW`, `CAN_ISOTP`, `CAN_J1939` |
| infrastructure | `CAN_DEV`, `CAN_NETLINK`, `CAN_CALC_BITTIMING` |
| virtual / test | `CAN_VCAN`, `CAN_VXCAN`, `CAN_DUMMY` |
| SoC | `CAN_M_CAN`, `CAN_M_CAN_PLATFORM` |
| USB adapters | `CAN_GS_USB`, `CAN_PEAK_USB`, `CAN_8DEV_USB` |
| traffic control | `NET_SCHED`, `NET_SCH_NETEM`, `NET_SCH_TBF`, `NET_CLS_BASIC`, `NET_CLS_U32`, `NET_EMATCH`, `NET_EMATCH_CANID` |
| systemd | `BPF_SYSCALL`, `CGROUP_BPF`, `MEMCG`, `CGROUP_PIDS`, `CGROUP_SCHED` |
| versioning | `LOCALVERSION_AUTO` (git hash in the kernel version) |

The CAN drivers for other SoCs from `multi_v7_defconfig` (AT91, FlexCAN, SUN4I,
Xilinx, C_CAN, RCAR, MCP251X) are switched off.

### Build

```bash
./mk-kernel.sh
```

This creates `build/linux/.config` (only if it doesn't exist yet), builds
`zImage`, the device trees and the modules and packs the update archive
`out/kernel-<version>.tar.gz` with

```
boot/zImage
boot/stm32mp157a-dk1.dtb
boot/config-<version>
boot/System.map-<version>
usr/lib/modules/<version>/...
```

`<version>` looks like `7.4.0-rc5-00001-g2ace6d2d345f` - each git commit gets its
own module directory, so the fallback kernel keeps its matching modules.

## Debian root filesystem (as user root)

Create the stage 1 root filesystem in `rootfs`. It is used for all boards:

```bash
./mk-rootfs.sh
```

Settings are passed as environment variables:

| Variable    | Default | Meaning |
| ----------- | ------- | ------- |
| `SUITE`     | `trixie` | Debian release, e.g. `forky` |
| `ROOT_PW`   | `root`  | password for `root` |
| `USER_NAME` | `stm`   | normal user (groups `sudo`, `dialout`) |
| `USER_PW`   | `stm`   | password of the normal user |
| `LOCALES`   | `en_US.UTF-8 de_DE.UTF-8` | locales to generate (ssh forwards your `LANG`/`LC_*`) |

For example:

```bash
ROOT_PW=secret USER_PW=secret ./mk-rootfs.sh
```

The default passwords are for lab use only - root is allowed to log in via ssh
with a password (`/etc/ssh/sshd_config.d/10-root-login.conf`). You can change
the passwords later on the board with `passwd`.

Installed packages: `systemd`, `dbus`, `systemd-resolved`, `systemd-timesyncd`,
`openssh-server`, `sudo`, `locales`, `iproute2`, `can-utils`, `less`,
`vim-tiny`, `bash-completion` and the build environment `build-essential`,
`git`, `pkg-config`, `bison`, `flex`, `libmnl-dev`, `libelf-dev`, `libcap-dev`
(enough to build can-utils and iproute2 from git on the board).

The static configuration contains DHCP on the ethernet port
(systemd-networkd), the apt sources, `kinstall` and `/root/stage2.sh`.
To recreate the root filesystem, remove it first: `rm -rf rootfs`.

## SD card (as user root)

These steps are done by hand. Replace `/dev/sdX` with your SD card - check
twice, all data on it is lost:

```bash
lsblk -o NAME,SIZE,TRAN,MODEL /dev/sdX
```
```bash
umount /dev/sdX? 2>/dev/null; sgdisk -o /dev/sdX
```
```bash
sgdisk --resize-table=128 -a 1 -n 1:34:545 -c 1:fsbl1 -n 2:546:1057 -c 2:fsbl2 -n 3:1058:5153 -c 3:ssbl -n 4:8192: -c 4:rootfs -A 4:set:2 /dev/sdX
```
```bash
sgdisk -p /dev/sdX
```

Check with `lsblk /dev/sdX` that the kernel shows exactly the four new
partitions. If you still see old partitions run `partx -u /dev/sdX` or replug
the card reader. Then write the boot loader and create the filesystem:

```bash
dd if=out/u-boot-spl.stm32 of=/dev/sdX1 conv=fsync
```
```bash
dd if=out/u-boot-spl.stm32 of=/dev/sdX2 conv=fsync
```
```bash
dd if=out/u-boot.img of=/dev/sdX3 conv=fsync
```
```bash
mkfs.ext4 -L rootfs -O ^orphan_file,^metadata_csum_seed /dev/sdX4
```

(`orphan_file` and `metadata_csum_seed` are newer ext4 features that boot
loaders may not support.) Mount the partition and fill it - the second argument
is the host name of the board:

```bash
mount /dev/sdX4 mnt
```
```bash
./fill-rootfs.sh mnt stm1
```
```bash
umount mnt
```

`fill-rootfs.sh` takes the newest kernel archive from `out` (or the one
given as third argument) and writes `/etc/hostname`, `/etc/hosts`, `/etc/fstab`
and `/boot/extlinux/extlinux.conf`.

## First boot

Insert the SD card, start minicom and power the board. U-Boot shows a boot menu:

```
STM32MP157A-DK1 stm1
1:      new
2:      old
3:      setup
```

| Entry   | Kernel | Purpose |
| ------- | ------ | ------- |
| `new`   | `/boot/zImage` + `stm32mp157a-dk1.dtb` | normal boot |
| `old`   | `/boot/zImage.old` + `.dtb.old` | previous kernel (fallback after `kinstall`) |
| `setup` | `/boot/zImage` with `init=/bin/sh` | first boot (stage 2) |

At the first boot `setup` is the default and you get a root shell (`#`).
The board has no battery backed RTC, so set the time first and run stage 2:

```bash
date -s '2026-12-01 12:00'
```
```bash
/root/stage2.sh
```

Stage 2 configures all packages natively on the board - this takes a while
(dpkg runs with `force-unsafe-io` during this step to spare the SD card).
At the end it creates the users, enables the services and switches the default
boot entry to `new`. Then reboot:

```bash
exec /bin/sh
```
```bash
mount -o remount,ro /
```
```bash
echo b > /proc/sysrq-trigger
```

Stage 2 has replaced the running shell and the C library. `exec /bin/sh`
starts the new shell, so that the old (deleted) files are released - otherwise
`mount -o remount,ro /` fails with *mount point is busy*. The last command
reboots directly via the kernel (magic SysRq): `reboot` is systemd's
`systemctl`, which doesn't work without systemd on a read-only root filesystem.

The board boots into Debian with a login prompt on the serial console. Log in
with `stm` / `stm` (or your passwords) and get the IP address:

```bash
ip -br a show end0
```

From now on you can work via ssh (`ssh stm@stm1`).

### Second board

Repeat [SD card](#sd-card-as-user-root) and [First boot](#first-boot) with another SD card
and another host name (e.g. `stm2`). `rootfs` is not modified by
`fill-rootfs.sh` and can be reused.

## Using CAN

The M_CAN drivers are loaded automatically:

```
m_can_platform 4400e000.can can0: device registered (irq=74, version=32)
m_can_platform 4400f000.can can1: device registered (irq=75, version=32)
```

The CAN clock is 24 MHz (`clock 24000000` in `ip -d link show can0`).
Configure CAN FD with 500 kbit/s arbitration and 2 Mbit/s data bitrate (as user root):

```bash
ip link set can0 up type can bitrate 500000 dbitrate 2000000 fd on
```
```bash
ip link set can1 up type can bitrate 500000 dbitrate 2000000 fd on
```
```bash
ip -d link show can0
```

With `can0` and `can1` connected (and 120 Ohm termination at both ends):

```bash
candump can1 &
```
```bash
cangen can0 -f -b -n 10
```

To use the current can-utils or iproute2 from git, build them on the board, e.g.:

```bash
git clone https://github.com/linux-can/can-utils.git && cd can-utils && make
```

The kernel messages go to the serial console (`console=ttySTM0,115200`,
console log level 7). Each line blocks the CPU for ~5 ms, which disturbs
timing measurements (e.g. cyclic `CAN_BCM` transmissions). Keep the
messages in `dmesg` only:

```bash
echo "kernel.printk = 4 4 1 7" > /etc/sysctl.d/20-printk.conf
```
```bash
sysctl -p /etc/sysctl.d/20-printk.conf
```

## Kernel updates

Build a new kernel on the host and copy the archive to the board:

```bash
./mk-kernel.sh
```
```bash
scp out/kernel-<version>.tar.gz stm@stm1:
```

On the board (as user root):

```bash
kinstall /home/stm/kernel-<version>.tar.gz
```
```bash
reboot
```

`kinstall` saves the running kernel and device tree as `/boot/zImage.old` and
`/boot/stm32mp157a-dk1.dtb.old`, then unpacks the archive. If the new kernel
doesn't boot, select `old` in the U-Boot menu on the serial console.
Check the running kernel with `uname -v` - the build counter (`#2`, `#3`, ...)
increases with every build.

Old module directories in `/usr/lib/modules` are not removed automatically -
delete the ones you don't need any more from time to time.

## Following mainline and keeping your own config

### Updating the kernel source

Your changes live on the local branch `dk1-can` on top of mainline. To update
to the latest mainline state, fetch mainline and rebase the branch onto it:

```bash
cd linux
```
```bash
git fetch origin && git rebase origin/master
```
```bash
cd ..
```

To build a release instead, rebase onto a tag, e.g. `git rebase v7.5`.
When the device tree patch is accepted upstream, `git rebase` drops it
automatically. Your own commits (driver changes etc.) go onto the same branch.

After an update to a new kernel version, recreate the configuration, so that the
fragments are applied to the new `multi_v7_defconfig`, then build as usual:

```bash
./mk-kernel.sh config && ./mk-kernel.sh
```

### Keeping your own config changes

`./mk-kernel.sh config` always recreates `.config` from
`multi_v7_defconfig` and the fragments. Changes made directly in `.config` (e.g.
with `menuconfig`) are **lost** at that point. To keep them, put them into the
fragment `stm-local.config` - it is merged last, so it can also override
settings from the other fragments:

```
# my additions
CONFIG_CAN_SLCAN=m
# CONFIG_CAN_DUMMY is not set
```

A convenient way to find the right lines is `menuconfig` plus `diffconfig`:

```bash
cp build/linux/.config build/config.before
```
```bash
make -C linux O=$PWD/build/linux ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- menuconfig
```
```bash
linux/scripts/diffconfig build/config.before build/linux/.config
```

`diffconfig` prints the changed options (e.g. `+CAN_SLCAN m`); add them as
`CONFIG_...` lines to `stm-local.config`. The fragments live outside the kernel
tree and are not touched by `git pull` or `git rebase`.

## Variants

### TTCAN on FDCAN1 with the mttcan driver

FDCAN1 of the STM32MP157 is a Bosch M_TTCAN (time-triggered CAN, ISO
11898-4). The project [mttcan](https://github.com/hartkopp/mttcan/tree/dk1-mttcan)
ports the NVIDIA `mttcan` driver to mainline and uses it for FDCAN1, FDCAN2
stays with `m_can`. The patch series is in
[debian-trixie-2026/mttcan](debian-trixie-2026/mttcan). It also contains two
changes of the CAN core that are useful without TTCAN: `can: rx-offload: do
not count echo frames as received frames` (also used by `m_can`) and `can:
bcm: add TX_TIMER_FORWARD for phase stable cyclic transmissions` (new
TX_SETUP flag: the mean period of a cyclic transmission equals the interval).

Apply the series after the two device tree patches (in `linux`):

```bash
git am ../mttcan/*.patch
```

and enable the driver in `stm-local.config`:

```
CONFIG_CAN_MTTCAN=m
```

Then build and install the kernel as usual (`./mk-kernel.sh`, `kinstall`).
FDCAN1 (`4400e000.can`) is bound to `mttcan`, FDCAN2 (`4400f000.can`) to
`m_can`; the names `can0`/`can1` depend on the probe order (check with
`ls /sys/bus/platform/devices/4400e000.can/net/`). Without further
configuration FDCAN1 works in event-driven mode like `m_can`. The
time-triggered modes are configured via debugfs, see
[API.md](https://github.com/hartkopp/mttcan/blob/dk1-mttcan/API.md). The test
scripts are in
[scripts/](https://github.com/hartkopp/mttcan/blob/dk1-mttcan/scripts/README.md)
(clone the repository on the board, needs `python3` for the `CAN_BCM` time
master: `apt install --no-install-recommends python3`). Set the console log
level low before measurements (see [Using CAN](#using-can)).

### A fuller system with graphics (untested)

The board has an HDMI output (SiI9022 bridge) and an audio codec (CS42L51).
`multi_v7_defconfig` already contains the drivers (`DRM_STM`, `DRM_SII902X`,
`SND_SOC_STM32_SAI`, `SND_SOC_CS42L51_I2C`, ...) - they are only removed by
`stm-slim.config`. To get them back:

* remove the section *no graphics, multimedia, audio, HDMI-CEC, display
  backlight* from `stm-slim.config` (and whatever else you need, e.g.
  `# CONFIG_INPUT_TOUCHSCREEN is not set`), or
* drop `stm-slim.config` completely in `mk-kernel.sh` to build the full
  `multi_v7_defconfig` (much longer build, ~25 MB archive).

Then run `./mk-kernel.sh config && ./mk-kernel.sh` and install the kernel
with `kinstall`. On the Debian side install the graphical packages on the board,
e.g. `apt install weston` for a Wayland compositor or a desktop task like
`apt install task-lxqt-desktop`. Keep in mind that the board has 512 MB RAM.

### Debian forky

Debian *forky* is the current testing release (future Debian 14). Either create
the root filesystem with forky directly (as user root):

```bash
SUITE=forky ./mk-rootfs.sh
```

This has been tested: the rest of the setup (SD card, first boot, stage 2,
kernel updates) is exactly the same as for trixie. The apt sources then only
contain the `forky` suite - testing has no separate `-updates` and `-security`
suites.

or upgrade an existing trixie system on the board: replace the `Suites:` line in
`/etc/apt/sources.list.d/debian.sources` with `Suites: forky`, remove the
`debian-security` section, and run

```bash
apt update && apt full-upgrade
```

Testing has no regular security support.

## Troubleshooting

| Symptom | Explanation |
| ------- | ----------- |
| `WARNING 500mA power supply detected` in U-Boot | use a 5V / 3A supply on CN6, otherwise the board may crash under load |
| no input possible in minicom | switch off hardware flow control |
| `setlocale: LC_CTYPE: cannot change locale` after ssh login | your host sends a locale that is not generated on the board: add it to `/etc/locale.gen` and run `locale-gen` (or set `LOCALES` for `mk-rootfs.sh`) |
| `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED` | the board got a new ssh host key (new SD card): `ssh-keygen -R stm1` on the host |
| `mount: /: mount point is busy` after stage 2 | run `exec /bin/sh` first (see [First boot](#first-boot)); if you rebooted without remounting, `EXT4-fs: recovery required` at the next boot is harmless |
| `watchdog: watchdog0: watchdog did not stop!` at reboot | harmless, the hardware watchdog started by U-Boot keeps running |
| commands not found in the `setup` shell | `export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin` |

---

*Documented by Claude Opus 5.5*
