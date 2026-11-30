# M_CAN on STM32MP157A-DK1 - OpenSTLinux 2020 (historical)

This is the original software setup from January 2020, based on the ST
OpenSTLinux Developer Package with the ST Linux 4.19 kernel.
It is kept for reference. For a current setup see
**[Debian Trixie with a mainline kernel (2026)](DebianTrixie2026.md)**.

The hardware setup is described in the [README](README.md).

### Software setup

In fact the STM wiki is very good and up-to-date, so it can be followed to set up your system to build your own Linux kernel: [Installing the Linux kernel](https://wiki.st.com/stm32mpu/wiki/STM32MP1_Developer_Package#Installing_the_Linux_kernel)

The key points:
* Install the SDK
* Install the Linux kernel source

**Before compiling the kernel** with the cross compiler from the SDK **the following 3 patches need to be copied** to the **existing 30 patches** in the `linux-stm32mp-4.19-r0` directory:

* [0031-stm32mp157a-dk1-dts-add-two-M_CAN-pin-assignment-sup.patch](/openstlinux-2020/patches/0031-stm32mp157a-dk1-dts-add-two-M_CAN-pin-assignment-sup.patch) (dts tree mod: route CAN pins to CN2)
* [0032-stm32mp157a-dk1-config-fix-CAN-driver-support.patch](/openstlinux-2020/patches/0032-stm32mp157a-dk1-config-fix-CAN-driver-support.patch) (modification of default config for *better* CAN support)
* [0033-can-m_can-implement-errata-Needless-activation-of-MR.patch](/openstlinux-2020/patches/0033-can-m_can-implement-errata-Needless-activation-of-MR.patch) ([missing M_CAN patch](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/commit?h=linux-4.19.y&id=486954277fc1e18da5cf6c3110296b443cdecbaa) from [4.19.y stable](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/log/?h=linux-4.19.y) tree)

These 3 patches can be found in the [openstlinux-2020/patches](/openstlinux-2020/patches) directory.

**After copying the 3 patches** to the `linux-stm32mp-4.19-r0` directory just follow the steps in the [README.HOW_TO.txt](https://wiki.st.com/stm32mpu/nsfr_img_auth.php/b/b9/Linux.README.HOW_TO.txt) which can also be found in that directory to **build and finally install** the new kernel on the target.

The STM wiki states: **The README.HOW_TO.txt helper file is THE reference for the Linux kernel build** - and they are right.

### What changed since then

* Patch 0033 (M_CAN errata "Needless activation of MRAF irq") is part of every
  mainline and stable kernel since 2019.
* Patch 0032 (defconfig) is replaced by the config fragments in
  [debian-trixie-2026](/debian-trixie-2026).
* Patch 0031 (device tree) is replaced by a mainline version: mainline already
  contains the `m_can1_pins_b` (PA12/PA11) group, but its `m_can2_pins_a` group
  uses **PB5** as CAN2_RX - which is not available on CN2. The new patch adds an
  `m_can2_pins_b` group with PB13/PB12, so the wiring stays the same.
* The ST wiki links above may have moved in the meantime.

---

*Documented by Claude Opus 5.5*
