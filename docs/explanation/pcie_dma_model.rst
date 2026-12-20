PCIe DMA Model
==============

This page explains how ``axi-pcie-core`` moves data between host memory and
the FPGA application over PCIe.  The central entity is ``AxiPcieDma``, which
wraps surf's ``AxiStreamDmaV2`` engine and presents per-lane AXI-Stream
interfaces to the application.

Inbound and Outbound FIFOs
--------------------------

**Inbound (IB)** refers to data flowing from the FPGA application into the
PCIe core (``dmaIbMasters``), which the DMA engine writes to the host.
**Outbound (OB)** refers to data flowing out of the PCIe core to the FPGA
application (``dmaObMasters``), which the DMA engine read from the host.

``AxiPcieDma`` instantiates one ``AxiStreamDmaV2`` lane for each DMA channel.
Each lane contains a dedicated IB FIFO (FPGA application → host) and a
dedicated OB FIFO (host → FPGA application).  The number of lanes is set by
the ``DMA_SIZE_G`` generic (maximum 8).  ``AxiPcieCrossbar`` provides
``DMA_SIZE_G + 2`` AXI4 slave ports: one PIP write port (slot 0; its read
side is unused), one port per DMA lane, and one user general-purpose port.
The largest pre-built crossbar variant has 10 slave ports, which is what
limits ``DMA_SIZE_G`` to 8.

Descriptor Rings
----------------

The driver hands free host DMA buffers to ``AxiStreamDmaV2`` by writing
descriptors (buffer physical address + buffer ID) into the engine's on-chip
descriptor FIFOs through the BAR0 DMA registers (``0x0000_0000``); the engine
does not fetch descriptors over PCIe.  After a transfer completes, the engine
writes a completion record into a host-resident return ring through that
lane's AXI4 write port on ``AxiPcieCrossbar``, signalling the driver that the
buffer is ready.

DMA buffer addresses are limited to 40 bits (``AxiStreamDmaV2Desc`` packs them
into ``address(39:4)``), even though the internal AXI4 bus uses 64-bit
addresses (``ADDR_WIDTH_C = 64`` in ``AXI_PCIE_CONFIG_C``).  The ``datadev``
driver sets its streaming and coherent DMA masks from the address width
reported in DMA register 0x034, so all DMA memory lands in the low 1 TB of
host physical address space.

Back-Pressure via tReady
------------------------

``tReady`` is the AXI-Stream handshake signal asserted by a slave to accept a
data beat from its upstream master.  When a downstream application sink
de-asserts ``tReady`` it stalls ``AxiStreamDmaV2`` OB delivery on that lane,
which in turn stalls ``AxiPcieDma``, and the lane stops issuing PCIe read
requests for that DMA channel.  Conversely, when an application source has
no data to send it simply de-asserts ``tValid``; this produces no IB beats and
does not affect other lanes.

This is the canonical SLAC AXI-Stream back-pressure model: the FPGA
application must keep its OB sink draining fast enough to absorb the expected
PCIe throughput, or it must accept that the OB FIFO will fill and PCIe
transfers will stall on that lane.  Per-lane IB/OB traffic monitors (accessible
at BAR0 offsets ``0x0006_0000`` and ``0x0006_8000``) can be used to observe
stall conditions.

DMA IRQ Flow
------------

When ``AxiStreamDmaV2`` completes one or more transfers it asserts the
level-sensitive ``dmaIrq`` output of ``AxiPcieDma``.  How that level reaches
the host depends on the PCIe PHY family:

- **UltraScale+ boards** (U50, U55C, U200, U250, U280, C1100, VCU128,
  KCU116, XUP-VV8): the PHY wrapper instantiates
  ``AxiPcieUltrascalePlusIrqFsm``, which drives the PHY's ``usr_irq_req`` /
  ``usr_irq_ack`` handshake.  The FSM raises ``usrIrqReq`` when ``dmaIrq``
  asserts, waits for the first ``usrIrqAck``, then holds the request until
  ``dmaIrq`` clears (or a 250 000 000 cycle timeout, about 1 s at 250 MHz)
  and drops it.  For legacy INTx, the PHY returns a second ack when it sends
  ``Deassert_INTA``, so the FSM waits for that ack before returning to idle.
  For MSI or MSI-X there is no deassert message and no second ack, so the FSM
  returns to idle directly.  The FSM selects the handshake at run time from
  its ``msiEnable`` / ``msixEnable`` inputs, which the KCU116, U55C, C1100,
  and XUP-VV8 wrappers drive from the PHY's ``msi_enable`` status output.
  Wrappers that leave these inputs unconnected always use the INTx handshake.
- **UltraScale boards** (KCU1500, KCU105, PC821, AlphaData KU3,
  PgpCard G4): ``dmaIrq`` drives the PHY's ``intx_msi_request`` input
  directly.  The KCU1500 PHYs (standard and extended) advertise
  single-vector MSI plus INTA, so the IP sends MSI when the host enables it
  and INTx otherwise.  The KCU105, PC821, AlphaData KU3, and PgpCard G4 PHYs
  have no MSI capability and always raise legacy INTA.
- **Versal boards** (V80): the board supports only MSI interrupts.
  ``dmaIrq`` is serviced by ``XilinxAlveoV80CpmManager``, which writes the CPM5
  ``TX_IRQ_CSR`` register (``0xFCEA0E7C``) over the ``sAxiLpd`` port, routed
  through ``axi_noc_0`` into the CIPS ``NOC_PMC_AXI_0`` port, to raise the MSI
  directly.  This is necessary because the CPM interrupt interface was not
  delivering the interrupt.  (The same manager also performs a one-time set of
  CPM5 configuration register writes at start-up.)

The host-side ``datadev`` kernel driver (``aes-stream-drivers``) services the
interrupt: it reads the completion records from the return rings, writes
free buffers back into the descriptor FIFOs, and wakes the userspace readers
(for example ``rogue.hardware.axi.AxiStreamDma``) waiting on the device node.

End-to-End Data-Flow Diagram
----------------------------

The diagram below traces both the IB path (FPGA application → host) and the
OB path (host → FPGA application), including the return-ring and IRQ paths:

.. code-block:: text

    Host (DMA buffers + return rings in host physical memory)
      |
      |  PCIe lanes (Gen3 x8, Gen3 x16, Gen4 x8 or Gen5 x8, board-dependent)
      |
      v
    PCIe PHY (per-board .dcp wrapper, 250 MHz recovered clock)
      |                                      ^
      |  BAR0 AXI4 master                    |  DMA AXI4 slave
      |  (regReadMaster/regWriteMaster)      |  (dmaReadMaster/dmaWriteMaster)
      v                                      |
    AxiPcieReg                           AxiPcieDma
    (AXI4 to AXI-Lite bridge and BAR0      |
     crossbar: DMA control, PHY,           +--- AxiPcieCrossbar (DMA_SIZE_G + 2 slaves -> 1 master)
     AxiVersion, SysMon, PROM, I2C,        |      slot 0 = PIP write (read side unused)
     GPU, application)                     |      slots 1..DMA_SIZE_G = DMA lanes
                                           |      slot DMA_SIZE_G+1 = user AXI4 port
                                           |
                                           +--- AxiStreamDmaV2 engine, DMA_SIZE_G lanes
               |
               |  IB path (FPGA application -> host)
               +--- IB FIFO 0 <-- dmaIbMasters[0]  <- application lane 0
               +--- IB FIFO 1 <-- dmaIbMasters[1]  <- application lane 1
               +--- ...
               +--- IB FIFO N <-- dmaIbMasters[N]  <- application lane N
               |
               |  OB path (host -> FPGA application)
               +--- OB FIFO 0 --> dmaObMasters[0]  -> application lane 0
               +--- OB FIFO 1 --> dmaObMasters[1]  -> application lane 1
               +--- ...
               +--- OB FIFO N --> dmaObMasters[N]  -> application lane N
               |
               |  Return-ring path (completion writes on the DMA lane slots)
               +--- completion records --> host return rings
               |
               |  IRQ path
               +--- dmaIrq -> AxiPcieUltrascalePlusIrqFsm -> usrIrqReq (UltraScale+)
               |    dmaIrq -> intx_msi_request              (UltraScale)
                                                                  |
                                                                  v
                                                     PCIe PHY -> host INTx / MSI / MSI-X
