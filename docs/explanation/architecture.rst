Architecture
============

Overview
--------

Every board support module in ``axi-pcie-core`` follows the same structural
pattern.  The per-board entity ``<Board>Core`` instantiates three top-level
subsystems:

* a PCIe PHY wrapper (board-specific IP delivered as a pre-built ``.dcp``
  checkpoint),
* ``AxiPcieReg``: the BAR0 AXI-to-AXI-Lite bridge and 15-slave register
  crossbar, and
* ``AxiPcieDma``: the AXI-Stream data-plane DMA engine.

All DMA and register logic runs synchronously on a single 250 MHz system clock
(``DMA_CLK_FREQ_C``) sourced from the PCIe PHY's recovered reference clock.
Application logic on a separate ``appClk`` domain is decoupled via
``surf.AxiLiteAsync`` bridges inside ``AxiPcieReg``.

AXI-Lite Register Tree
----------------------

``AxiPcieReg`` bridges the AXI4 BAR0 register bus from the PCIe PHY down to a
15-slave AXI-Lite crossbar.  The bridge uses
``surf.AxiToAxiLite``; write transactions are pre-filtered by
``AxiPcieRegWriteMux``, which separates PCIe Intercommunication Protocol (PIP)
writes from normal register writes before the bridge.  The I2C slot is
handled by ``AxiPcieRegI2c``, which splits it into proxy and non-proxy windows
with ``I2C_FAST_EN_G``.  In that case ``AxiPcieRegReadOrder`` sits between the
bridge and the crossbar and holds each new read until earlier writes have
completed, so a read to any slot cannot pass a posted write that is stalled
behind the slow non-proxy I2C path.

The diagram below shows the BAR0 AXI-Lite crossbar fan-out.  Base addresses
are sourced from the ``XBAR_CONFIG_C`` constant in
``AxiPcieReg.vhd``:

.. code-block:: text

    Host
      |  BAR0 (AXI4, 256- or 512-bit per DATA_BYTES_C, 64-bit addr)
      v
    AxiPcieReg  (AXI4 -> AXI-Lite bridge, 15-slave crossbar)
      |
      +--[0x0000_0000]  DMA control         (AxiStreamDmaV2 descriptor engine)
      +--[0x0001_0000]  PCIe PHY CSR        (per-board PHY status / config)
      +--[0x0002_0000]  AxiVersion          (build info, device DNA, ICAP)
      +--[0x0002_4000]  Sysmon              (SYSMON: die temperature / voltage)
      +--[0x0002_8000]  GPU async           (AxiGpuAsyncCore, appClk domain)
      +--[0x0003_0000]  BPI flash           (AxiMicronMt28ewReg, boot PROM)
      +--[0x0004_0000]  SPI flash 0         (AxiMicronN25QCore, chip-select 0)
      +--[0x0005_0000]  SPI flash 1         (AxiMicronN25QCore, chip-select 1)
      +--[0x0006_0000]  IB stream monitor   (AXIS traffic monitor, inbound)
      +--[0x0006_8000]  OB stream monitor   (AXIS traffic monitor, outbound)
      +--[0x0007_0000]  I2C / I2C mux       (AxiPcieRegI2c: AxiLiteMasterProxy -> board I2C)
      |     +--[0x0007_8000]  I2C (no proxy) but still with mux (BIT15 cleared -> board I2C, I2C_FAST_EN_G only)
      +--[0x0010_0000]  App region 1        (appClk domain, 1 MB)
      +--[0x0020_0000]  App region 2        (appClk domain, 2 MB)
      +--[0x0040_0000]  App region 3        (appClk domain, 4 MB)
      +--[0x0080_0000]  App region 4        (appClk domain, 8 MB)

The four application region slaves (indices 11 to 14) are merged by a second
AXI-Lite crossbar inside ``AxiPcieReg`` and exposed as a single
``appReadMaster`` / ``appWriteMaster`` pair that crosses to the application
clock domain via ``surf.AxiLiteAsync``.  On hardware, BAR0 accesses always
complete with an OKAY response: the AXI-to-AXI-Lite bridge is built with
``EN_SLAVE_RESP_G => false``, and the crossbars return OKAY for addresses that
match no slot.  Reads of unmapped addresses, and of slots whose device is not
built (for example the PROM slots for another ``BOOT_PROM_G``, or Sysmon with
``GEN_SYSMON_G = false``), return zero.  In Rogue simulation
(``ROGUE_SIM_EN_G = true``), both return ``AXI_RESP_DECERR``.

AXI-Stream DMA Channels
-----------------------

``AxiPcieDma`` instantiates surf's ``AxiStreamDmaV2`` engine and
``AxiPcieCrossbar``.  ``AxiPcieCrossbar`` presents ``DMA_SIZE_G + 2`` AXI4
slave ports feeding a single AXI4 master that connects to the PCIe PHY:
one PIP write port (slot 0; its read side is unused), up to eight DMA lane
ports, and one user general-purpose port.  ``DMA_SIZE_G`` selects one of
eight pre-built AXI Interconnect variants (3 to 10 slave ports) per data
width; the largest has 10 slave ports, so ``DMA_SIZE_G`` is bounded to 8.

Each DMA lane exposes two AXI-Stream channels to the application:

* **Inbound (IB)**: data flowing from the FPGA application into the PCIe
  core.  The application drives ``dmaIbMasters`` into the DMA engine, which
  writes the data into host DMA buffers over PCIe.
* **Outbound (OB)**: data flowing from the PCIe core to the FPGA
  application.  The DMA engine reads host DMA buffers over PCIe and drives
  ``dmaObMasters`` toward the application.

The IB/OB FIFO depth, descriptor back-pressure, and the DMA IRQ path are
described in the ``PCIe DMA Model`` page.

Board Abstraction: AxiPciePkg and AxiPcieSharedPkg
---------------------------------------------------

``AxiPciePkg.vhd`` (one per board or FPGA part, under
``hardware/<board>/rtl/``, ``core/`` or ``misc/`` depending on the board;
``XilinxVariumC1100`` reuses the U55c package) defines two compile-time
constants that the entire shared RTL parameterizes off:

* ``DMA_CLK_FREQ_C``: the system clock frequency in Hz (250.0E+6 = 250 MHz
  on all current boards).
* ``AXI_PCIE_CONFIG_C``: an ``AxiConfigType`` record with four fields:
  ``DATA_BYTES_C`` (bus width, e.g. 32 bytes = 256-bit for KCU1500),
  ``ADDR_WIDTH_C`` (64 bits on all boards), ``ID_BITS_C`` (4, meaning up to
  16 outstanding AXI IDs / DMA descriptors), and ``LEN_BITS_C`` (8, the AXI
  AWLEN/ARLEN field width).

A single shared RTL codebase under ``shared/rtl/`` serves boards with
different bus widths (32 B or 64 B on current boards; the crossbar and
resizer wrappers also keep a 16 B branch from retired boards) without any
per-board conditional compilation: the ``AxiPciePkg`` constants drive all
width-dependent parameters at VHDL elaboration time.

``AxiPcieSharedPkg.vhd`` (shared, under ``shared/rtl/``) defines a 32-bit
``HW_TYPE_*`` constant for every supported board, for example
``HW_TYPE_XILINX_KCU1500_C`` (0x0D), ``HW_TYPE_XILINX_U200_C`` (0x07),
``HW_TYPE_BITTWARE_XUP_VV8_VU13P_C`` (0x02).  ``AxiPcieReg`` writes the
active board's ``HW_TYPE_*`` value into ``userValues(9)`` of the
``AxiVersion`` register block, allowing software (PyRogue /
``rogue.hardware.axi.AxiMemMap``) and downstream firmware to identify the
carrier at runtime without hard-coded magic numbers.

Together, ``AxiPciePkg`` (compile-time per-board bus sizing) and
``AxiPcieSharedPkg`` (compile-time cross-board identity taxonomy) form the
complete board abstraction layer.
