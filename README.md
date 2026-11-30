# M_CAN-on-STM32MP157A-DK1
### Tutorial to enable and use the two M_CAN IP cores on the STM32MP157A-DK1 dev kit

The [STM32MP157A-DK1 discovery kit](https://www.st.com/content/st_com/en/products/evaluation-tools/product-evaluation-tools/mcu-mpu-eval-tools/stm32-mcu-mpu-eval-tools/stm32-discovery-kits/stm32mp157a-dk1.html) for the STM32MP157 SoC contains two Bosch M_CAN IP cores (one M_CAN and one MTT_CAN) that support CAN FD.

In opposite to the [STM32MP157C-DK2 discovery kit](https://www.st.com/content/st_com/en/products/evaluation-tools/product-evaluation-tools/mcu-mpu-eval-tools/stm32-mcu-mpu-eval-tools/stm32-discovery-kits/stm32mp157c-dk2.html) the STM32MP157A-DK1 does not provide a connector (including  CAN Transceiver and SUB-D9 connector) to access the M_CAN CAN controllers. Btw. the STM32MP157C-DK2 provides only the access to **one** of the two available CAN IP cores.

To access the two CAN controllers on the STM32MP157A-DK1 we need to ...
* change the device tree to route the CAN specific pins to the CN2 connector
* connect the CAN pins to CAN transceivers and finally to a SUB-D9 connector

The final setup could probably look like this:
 
![Transceiver on old IDE cable](/pictures/MCAN-TRX-Hardware.jpg)

Two CAN FD transceivers sticked on an old IDE cable

### Software setup

The hardware setup below stays the same - the software setup depends on the
Linux distribution and kernel you want to run on the board:

* **[Debian Trixie with a mainline kernel (2026)](DebianTrixie2026.md)** (recommended)
  Debian 13 (or Debian testing *forky*), a current mainline Linux kernel and
  U-Boot. Minimal system with serial console, ethernet, ssh, CAN tools and a
  native build environment. Covers building the SD card image, a slim kernel
  configuration and a fast kernel update workflow.
  Files: [debian-trixie-2026](/debian-trixie-2026)

* **[OpenSTLinux with the ST 4.19 kernel (2020)](OpenSTLinux2020.md)** (historical)
  The original 2020 setup based on the ST Developer Package.
  Files: [openstlinux-2020/patches](/openstlinux-2020/patches)

Both setups route the CAN pins to the CN2 connector exactly as described below,
so the same transceiver hardware works with both of them.

### Hardware setup

The hardware consists of two CAN FD transceivers (that also support Classic CAN 2.0) and some cabling:

* 2x CAN FD capable CAN bus transceivers, e.g. [MCP 2562FD-E/SN](https://www.reichelt.de/bus-controller-1-treiber-1-empfaenger-so-8-mcp-2562fd-e-sn-p153639.html)
* 2x SO8 PCB adapters, e.g. [RE899](https://www.reichelt.de/adap-so8-so8w-hsop8-htsop8-sop8-p-1-27-mm-re-899-p167700.html)
* old 40 pin IDE cable found in the junk box in the basement :sunglasses:
* some twisted CAN cable (if available - same junk box)
* 2x SUB-D9 connectors

I soldered the two PCBs head-to-head on the back to handle only one PCB and finally fixed the PCB with some double-sided adhesive tape on the IDE cable after soldering the pins.

The pins to connect for **FD_CAN1**:

TRX Function | TRX Pin | CN2 Pin | CN2 Function
------------ | ------- | ------- | ------------
TXD   | 1 | 03 | FDCAN1_TX
VSS   | 2 | 06 | GND
VDD   | 3 | 02 | +5V
RXD   | 4 | 05 | FDCAN1_RX
VIO   | 5 | 01 | +3V3
CAN_L | 6 | -  | (CAN_L to SUB-D9 pin 2)
CAN_H | 7 | -  | (CAN_H to SUB-D9 pin 7)
STBY  | 8 | 09 | GND

The pins to connect for **FD_CAN2**:

TRX Function | TRX Pin | CN2 Pin | CN2 Function
------------ | ------- | ------- | ------------
TXD   | 1 | 36 | FDCAN2_TX
VSS   | 2 | 20 | GND
VDD   | 3 | 04 | +5V
RXD   | 4 | 10 | FDCAN2_RX
VIO   | 5 | 17 | +3V3
CAN_L | 6 | -  | (CAN_L to SUB-D9 pin 2)
CAN_H | 7 | -  | (CAN_H to SUB-D9 pin 7)
STBY  | 8 | 14 | GND

I made an ugly sketch before soldering my head-to-head PCBs which also depicts a change as I didn't get the DTS right at the first time. Only specific pins can be used to route the CAN IP connections.
See details in "Discovery kits with STM32MP157 MPUs - User manual" (DevKit-en.DM00591354.pdf page 31 & 32).

Function | BGA pin | CN2 pin
-------- | ------- | -------
FDCAN1_RX (also I2C5_SCL) | PA11 | 05
FDCAN1_TX (also I2C5_SDA) | PA12 | 03
FDCAN2_RX (also USART3_RX) | PB12 | 10
FDCAN2_TX (also USART3_CTS) | PB13 | 36

I2C5 and USART3 were *already* both set to "disabled" in the STM32MP157A-DK1 DTS file before.
So we won't have any interference on these pins.

Many thanks to [Alexandre Torgue](https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/commit/?id=e407626d2a2df50acc0ab566409843aa204f0d99) from STM for the M_CAN device tree snippet! I learned much from this *little hack* to use the M_CAN IP cores on the STM32MP157A-DK1.

Please let me know if you find any mismatch between the description above and the photo below. It should tell the same.
This description has been summarized to my best knowledge. If you are unsure please double check with the STM documentation. If you can't solder things ask someone else. **You can use this description as-is at your own risk!**

Oliver Hartkoppp 2020-01-28 (software setup updated 2026-11)

![Ugly-sketch](/pictures/MCAN-TRX-Schematic.jpg)
