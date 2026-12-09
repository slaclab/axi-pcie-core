#-----------------------------------------------------------------------------
# This file is part of the 'axi-pcie-core'. It is subject to
# the license terms in the LICENSE.txt file found in the top-level directory
# of this distribution and at:
#    https://confluence.slac.stanford.edu/display/ppareg/LICENSE.html.
# No part of the 'axi-pcie-core', including this file, may be
# copied, modified, propagated, or distributed except according to the terms
# contained in the LICENSE.txt file.
#-----------------------------------------------------------------------------

import pyrogue              as pr
import surf.axi             as axi
import surf.devices.micron  as micron
import surf.devices.nxp     as nxp
import surf.devices.silabs  as silabs
import surf.xilinx          as xil

import surf.devices.transceivers as xceiver

import axipcie as pcie
import click
import time


# Default per-slot transceiver class for boards with configurable slots.
# The list length sets the required transceiverClass length when overridden.
_DEFAULT_TRANSCEIVERS = {
    'BittWareXupVv8Vu9p':  [xceiver.Qsfp]*4,
    'BittWareXupVv8Vu13p': [xceiver.Qsfp]*4,
    'SlacPgpCardG4':       [xceiver.Qsfp]*2, # third cage is a fixed SFP, not configurable
    'XilinxKcu1500':       [xceiver.Qsfp]*2,
    'XilinxAlveoU200':     [xceiver.Qsfp]*2,
    'XilinxAlveoU250':     [xceiver.Qsfp]*2,
    'XilinxAlveoU55c':     [xceiver.Qsfp]*2,
    'XilinxVariumC1100':   [xceiver.Qsfp]*2,
}

# GT channel driver (surf.xilinx) of the serial transceivers of each boardType,
# for applications that expose the GT DRP of their lanes (eye scan, link tuning)
GT_CHANNEL_CLASS = {
    'SlacPgpCardG4':     xil.Gthe3Channel,
    'XilinxKcu1500':     xil.Gthe3Channel,
    'XilinxAlveoU200':   xil.Gtye4Channel,
    'XilinxVariumC1100': xil.Gtye4Channel,
}

# String label -> transceiver class.
_TRANSCEIVER_DISPATCH = {
    'QSFP':    xceiver.Qsfp,
    'SFP':     xceiver.Sfp,
    'QSFP-DD': xceiver.QsfpDd,
}


class AxiPcieCore(pr.Device):
    """This class maps to axi-pcie-core/shared/rtl/AxiPcieReg.vhd"""
    def __init__(self,
                 description  = 'Base components of the PCIe firmware core',
                 useBpi       = False,
                 useGpu       = False,
                 useSpi       = False,
                 usePmc       = False,
                 transceiverClass = [None],
                 numDmaLanes  = 1,
                 boardType    = None,
                 extended     = False,
                 sim          = False,
                 gpuShowBuffs = False,
                 **kwargs):

        # Resolve per-slot transceiver classes BEFORE super().__init__() so a
        # ValueError on bad input does not leave a partially-constructed
        # pyrogue Device holding leaked worker threads.
        # Per-entry None in transceiverClass skips that slot (no device added).
        slotClasses = None
        if boardType in _DEFAULT_TRANSCEIVERS:
            defaults = _DEFAULT_TRANSCEIVERS[boardType]
            if transceiverClass == [None]:
                slotClasses = list(defaults)
            else:
                if len(transceiverClass) != len(defaults):
                    raise ValueError(
                        f'transceiverClass must be a list of {len(defaults)} '
                        f'entries for {boardType}; got len={len(transceiverClass)}')
                slotClasses = []
                for c in transceiverClass:
                    if c is None:
                        slotClasses.append(None)
                        continue
                    try:
                        slotClasses.append(_TRANSCEIVER_DISPATCH[str(c).upper()])
                    except KeyError as exc:
                        raise ValueError(
                            f'transceiverClass entry {exc} not in '
                            f'{{QSFP, SFP, QSFP-DD}}') from exc

        super().__init__(description=description, **kwargs)

        self.numDmaLanes = numDmaLanes
        self.startArmed  = True
        self.sim         = sim
        self.boardType   = boardType
        XIL_DEVICE_G     = None

        # AxiVersion Module
        self.add(pcie.PcieAxiVersion(
            offset       = 0x20000,
            expand       = False,
        ))

        # DMA AXI Stream Inbound Monitor
        self.add(axi.AxiStreamMonAxiL(
            name        = 'DmaIbAxisMon',
            offset      = 0x60000,
            numberLanes = self.numDmaLanes,
            expand      = False,
        ))

        # DMA AXI Stream Outbound Monitor
        self.add(axi.AxiStreamMonAxiL(
            name        = 'DmaObAxisMon',
            offset      = 0x68000,
            numberLanes = self.numDmaLanes,
            expand      = False,
        ))

        if not (self.sim):

            # PCI PHY status
            self.add(xil.AxiPciePhy(
                offset       = 0x10000,
                expand       = False,
            ))

            # Check if using GpuAsyncCore
            if useGpu:
                self.add(pcie.AxiGpuAsyncCore(
                    name        = 'AxiGpuAsyncCore',
                    offset      = 0x0002_8000,
                    expand      = True,
                    showBuffers = gpuShowBuffs,
                ))

            # Check if using BPI PROM (Micron MT28 or Cypress S29GL)
            if (useBpi):
                self.add(micron.AxiMicronMt28ew(
                    offset       =  0x30000,
                    expand       =  False,
                    hidden       =  True,
                ))

            # Check if using SPI PROM
            if (useSpi):
                for i in range(2):
                    self.add(micron.AxiMicronN25Q(
                        name         = f'AxiMicronN25Q[{i}]',
                        offset       =  0x40000 + (i * 0x10000),
                        expand       =  False,
                        addrMode     =  True, # True = 32-bit Address Mode
                        hidden       =  True,
                    ))

            # Check if using the Versal PMC OSPI flash (Alveo V80).  Its control
            # registers and DAC window live in BAR2, which the driver maps at
            # rogue address 0x2_0000_0000 (covers the Versal AXI space 1:1, so
            # phys P -> 0x2_0000_0000 + P).  Added disabled so it is never
            # read/polled on cards without that aperture; enable before use.
            if (usePmc):
                self.add(pcie.VersalPmc(
                    offset  = 0x2_0000_0000,
                    enabled = False,
                ))

            # I2C access is slow.  So using a AXI-Lite proxy to prevent holding up CPU during a BAR0 memory map transaction
            if not (extended):
                self.add(axi.AxiLiteMasterProxy(
                    name   = 'AxilBridge',
                    offset = 0x70000,
                ))

                # Check for the SLAC GEN4 PGP Card
                if (boardType == 'AbacoPc821'):
                    XIL_DEVICE_G = 'ULTRASCALE'

                elif (boardType == 'AlphaDataKu3'):
                    XIL_DEVICE_G = 'ULTRASCALE'

                elif (boardType == 'BittWareXupVv8Vu9p') or (boardType == 'BittWareXupVv8Vu13p'):

                    XIL_DEVICE_G = 'ULTRASCALE_PLUS'

                    self.add(pcie.BittWareXupVv8QsfpGpio(
                        name    = 'QsfpGpio',
                        offset  = 0x73000,
                        memBase = self.AxilBridge.proxy,
                        enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                    ))

                    for i, cls in enumerate(slotClasses):
                        if cls is None:
                            continue
                        self.add(cls(
                            name    = f'{cls.__name__}[{i}]',
                            offset  = i*0x1000+0x74000,
                            memBase = self.AxilBridge.proxy,
                            enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                        ))

                elif (boardType == 'SlacPgpCardG4'):

                    XIL_DEVICE_G = 'ULTRASCALE'

                    for i, cls in enumerate(slotClasses):
                        if cls is None:
                            continue
                        self.add(cls(
                            name    = f'{cls.__name__}[{i}]',
                            offset  = i*0x1000+0x70000,
                            memBase = self.AxilBridge.proxy,
                            enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                        ))

                    # Slot 2 is a fixed SFP cage (physical hardware, not configurable).
                    self.add(xceiver.Sfp(
                        name        = 'Sfp[2]',
                        offset      = 0x72000,
                        memBase     = self.AxilBridge.proxy,
                        enabled     = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                    ))

                    self.add(nxp.Sa56004x(
                        name        = 'BoardTemp',
                        description = 'This device monitors the board temperature and FPGA junction temperature',
                        offset      = 0x73000,
                        memBase     = self.AxilBridge.proxy,
                        enabled     = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                    ))

                elif (boardType == 'XilinxKcu1500'):

                    XIL_DEVICE_G = 'ULTRASCALE'
                    qsfpOffset = [0x74_000, 0x71_000]

                    for i, cls in enumerate(slotClasses):
                        if cls is None:
                            continue
                        self.add(cls(
                            name    = f'{cls.__name__}[{i}]',
                            offset  = qsfpOffset[i],
                            memBase = self.AxilBridge.proxy,
                            enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                        ))

                    # No proxy for Si570 access
                    self.add(silabs.Si570(
                        name = 'Si570',
                        factory_freq = 156.25,
                        max_freq = 810.0, # KCU1500 Si570 is a 10 to 810 MHz (grade B) part
                        offset = 0x78000 + 0x2_000,
                        enabled = False))

                elif (boardType == 'XilinxAlveoU200') or (boardType == 'XilinxAlveoU250'):

                    XIL_DEVICE_G = 'ULTRASCALE_PLUS'

                    for i, cls in enumerate(slotClasses):
                        if cls is None:
                            continue
                        self.add(cls(
                            name    = f'{cls.__name__}[{i}]',
                            offset  = i*0x1000+0x70000,
                            memBase = self.AxilBridge.proxy,
                            enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                        ))

                    # No proxy for Si570 access
                    self.add(silabs.Si570(
                        name = 'Si570',
                        factory_freq = 156.25,
                        max_freq = 810.0, # Alveo U200/U250 Si570 (570BAB000544DG) is a 10 to 810 MHz (grade B) part
                        offset = 0x78000 + 0x2_000,
                        enabled = False))

                elif (boardType == 'XilinxAlveoU55c') or (boardType == 'XilinxVariumC1100'):

                    XIL_DEVICE_G = 'ULTRASCALE_PLUS'
                    qsfpOffset = [0x0F_00_0000, 0x0F_10_0000]

                    self.add(silabs.Si5394(
                        offset  = 0x70000,
                        memBase = self.AxilBridge.proxy,
                        enabled = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                    ))

                    self.add(pcie.CmsSubsystem(
                        name       = 'CmsBridge',
                        offset     = 0x8000_0000,
                        memBase    = self.AxilBridge.proxy,
                        moduleType = 'QSFP',
                        numCages   = 2,
                    ))

                    for i, cls in enumerate(slotClasses):
                        if cls is None:
                            continue

                        # Tracks whether a module is actually seated in this
                        # cage. Starts True (device starts enabled, matching
                        # every other slotClasses branch); _start() below
                        # corrects it once the CMS Mailbox can be read.
                        #
                        # Passed as enableDeps rather than toggling .enable
                        # directly: EnableVariable.get()/.value() checks this
                        # dependency BEFORE a manually-set enable flag, and
                        # _updateBlockEnable() -- what actually gates hardware
                        # block transactions -- consults .value(), not the raw
                        # flag. So once this is set False, no later GUI click,
                        # EPICS put, or VirtualClient call can re-enable the
                        # device's block transactions, even by calling
                        # enable.set(True) directly. This matters because a
                        # register read on an empty cage triggers a real I2C
                        # transaction the CMS firmware NAKs, and
                        # _Mailbox._pollWorker has no exception handling
                        # around a failed/invalidated transaction -- one such
                        # failure can crash the single worker thread shared by
                        # every cage on this CmsBridge, breaking a populated
                        # cage too.
                        present = pr.LocalVariable(
                            name   = f'CagePresent[{i}]',
                            value  = True,
                            mode   = 'RW',
                            hidden = True,
                        )
                        self.add(present)

                        self.add(cls(
                            name       = f'{cls.__name__}[{i}]',
                            offset     = qsfpOffset[i],
                            memBase    = self.CmsBridge.proxy,
                            enabled    = False, # enabled=False because I2C are slow transactions and might "log jam" register transaction pipeline
                            enableDeps = [present],
                        ))

                        # SFP+ module in a QSFP cage (QSFP-to-SFP+ adapter): the CMS firmware only serves I2C address A0h.
                        # PG348 defines Extended I2C Addressing (MAILBOX word 3, BIT16) to select A2h, but notes it is
                        # "unused in QSFP mode" and "only supported in SFP+ modules". The U55C/C1100 cages are QSFP cages,
                        # and on hardware setting BIT16 still returns A0h data with no HOST_MSG_ERR_REG error.
                        # So hide the A2h (SFF-8472 diagnostics) variables mapped at byte offsets >= 256 since they are not accessible
                        if cls is xceiver.Sfp:
                            sfp = self.node(f'{cls.__name__}[{i}]')
                            a2h = [v for v in sfp.variables.values() if isinstance(v, pr.RemoteVariable) and (v.offset >= (256 << 2))]
                            for v in sfp.variables.values():
                                if (v in a2h) or any(d in a2h for d in v.dependencies):
                                    v.hidden = True

                elif (boardType == 'XilinxKcu105'):
                    XIL_DEVICE_G = 'ULTRASCALE'

                # UltraScale+ boards with no I2C devices behind the BAR0 I2C slot (SysMon only):
                #   XilinxKcu116:    XilinxKcu116Core leaves the AxiPcieReg I2C ports unconnected
                #   XilinxVcu128:    XilinxVcu128Core leaves the AxiPcieReg I2C ports unconnected
                #   XilinxAlveoU280: Si570 and QSFP I2C are reachable only through the satellite controller
                elif (boardType == 'XilinxKcu116') or (boardType == 'XilinxVcu128') or (boardType == 'XilinxAlveoU280'):
                    XIL_DEVICE_G = 'ULTRASCALE_PLUS'

                # SysMon Module
                if XIL_DEVICE_G is not None:
                    self.add(xil.AxiSysMonUltraScale(
                        offset       = 0x24000,
                        simpleViewList = [ 'Temperature',   'VccInt',   'VccAux',   'VccBram',
                                        'MaxTemperature','MaxVccInt','MaxVccAux','MaxVccBram',
                                        'MinTemperature','MinVccInt','MinVccAux','MinVccBram'],
                        XIL_DEVICE_G = XIL_DEVICE_G,
                    ))

    def _start(self):
        super()._start()

        # Check if not a simulation and armed for start
        if not (self.sim) and (self.startArmed):

            # # Get the number of DMA lanes built in the firmware
            # DMA_SIZE_G = self.AxiVersion.DMA_SIZE_G.get()

            # # Check if the number of software DMA lanes does not match the hardware
            # if ( self.numDmaLanes is not DMA_SIZE_G ):
            #     click.secho(f'WARNING: {self.path}.numDmaLanes = {self.numDmaLanes} != {self.path}.AxiVersion.DMA_SIZE_G = {DMA_SIZE_G}', bg='cyan')

            # Get the hardware type built in the firmware
            PCIE_HW_TYPE_G = self.AxiVersion.PCIE_HW_TYPE_G.getDisp()

            # Check if the software board type does not match the hardware
            if (self.boardType != PCIE_HW_TYPE_G) and (self.boardType is not None):
                errMsg = f'ERROR: {self.path}.boardType = {self.boardType} != {self.path}.AxiVersion.PCIE_HW_TYPE_G = {PCIE_HW_TYPE_G}'
                click.secho(errMsg, bg='red')
                raise ValueError(errMsg)

            # Disable an EMPTY QSFP/SFP cage before anything ever reads it.
            #
            # Boards on this branch (XilinxAlveoU55c, XilinxVariumC1100) read
            # transceivers through the CMS Mailbox. A register read on a cage
            # with no module triggers a real I2C transaction that the CMS
            # firmware NAKs, reported back as HOST_MSG_ERR_REG != 0 ('RESP:
            # 10' observed on hardware). See the CagePresent note above for
            # why that failure matters beyond just this one cage.
            #
            # QSFP_MODPRS_L is read through CMS_OP_READ_MODULE_LOW_SPEED_IO,
            # a GPIO status read at the connector, not an I2C transaction to
            # the module -- safe to read with nothing plugged in. 0 = present.
            # The LowSpeedIo device is always named 'QsfpLowSpeedIo[i]',
            # regardless of whether this cage holds a Qsfp or an Sfp (an
            # adapter): CmsSubsystem above is constructed with
            # moduleType='QSFP' unconditionally.
            if hasattr(self, 'CmsBridge'):
                for i in range(2):
                    xcvr = self.node(f'Qsfp[{i}]') or self.node(f'Sfp[{i}]')

                    if xcvr is None:
                        continue

                    lowSpeedIo = self.CmsBridge.node(f'QsfpLowSpeedIo[{i}]')

                    if lowSpeedIo is None:
                        continue

                    present = lowSpeedIo.QSFP_MODPRS_L.get(read=True) == 0

                    if not present:
                        # updateGroup() is required here, not cosmetic: a
                        # bare .set(False) does not propagate to the
                        # enableDeps listener outside an update group, which
                        # leaves the cage's blocks gated ON despite this flag
                        # reading False.
                        with self.root.updateGroup():
                            self.node(f'CagePresent[{i}]').set(False)

        # Set the flag
        self.startArmed = False

    def CardReset(self):
        # Send a local PCIe reset
        self.AxiVersion.UserRst()

        # Initialize watchdog counter
        watchdog_counter = 0
        watchdog_limit = 10  # 10 iterations of 0.1s = 1 second

        # Wait for the AXI-Lite to recover from reset
        while (watchdog_counter < watchdog_limit):
            if (not self.AxiVersion.AppReset.get()):
                watchdog_counter += 1
            else:
                watchdog_counter = 0  # Reset watchdog if condition is broken
            time.sleep(0.1)
