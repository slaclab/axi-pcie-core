#-----------------------------------------------------------------------------
# This file is part of the 'axi-pcie-core'. It is subject to
# the license terms in the LICENSE.txt file found in the top-level directory
# of this distribution and at:
#    https://confluence.slac.stanford.edu/display/ppareg/LICENSE.html.
# No part of the 'axi-pcie-core', including this file, may be
# copied, modified, propagated, or distributed except according to the terms
# contained in the LICENSE.txt file.
#-----------------------------------------------------------------------------

# Test methodology:
# - Sweep: A module read, then one failing mailbox transaction of each kind (a
#   cage with no module, a request that times out while it waits in the queue,
#   a register access that fails inside the worker, a burst of requests queued
#   behind a cage with no module), each followed by a normal module read.
#   Then the low speed I/O writes: QSFP_RESET_L (a posted write), a write
#   whose block shadow holds read only bits, and QSFP_LPMODE writes whose block
#   shadow holds QSFP_RESET_L=0.
# - Stimulus: Real Rogue transactions through the PyRogue CmsSubsystem against
#   a simulated CMS register window (CONTROL_REG, HOST_MSG_ERROR_REG, MAILBOX)
#   that answers the module I2C byte read and low speed I/O requests. By default
#   it answers before the host reads CONTROL_REG again, as a fast CMS can.
# - Checks: Each failure is reported on that transaction only; the mailbox
#   worker thread stays alive and the next module read succeeds; a request
#   whose caller already timed out is not sent to the mailbox; requests that
#   were queued behind a failed module are not sent either, and a request made
#   after the failure still is. QSFP_RESET_L sends CMS_OP_WRITE_MODULE_LOW_SPEED_IO
#   with QSFP_LPMODE cleared; a low speed I/O write sends only the host driven
#   bits; a QSFP_LPMODE write never sends QSFP_RESET_L=0.
# - Timing: Synchronous memory transactions with a bounded Rogue timeout, so a
#   dead worker shows up as a timeout instead of a hang.

import time

import pytest

pr = pytest.importorskip('pyrogue', reason='CmsSubsystem tests require Rogue/PyRogue')
rogue = pytest.importorskip('rogue', reason='CmsSubsystem tests require Rogue/PyRogue')
rim = pytest.importorskip('rogue.interfaces.memory')
pytest.importorskip('surf', reason='CmsSubsystem tests require the surf Python package')
pcie = pytest.importorskip('axipcie', reason='CmsSubsystem tests require python/ on PYTHONPATH')

CONTROL_REG  = 0x28018
HOST_MSG_ERR = 0x28304
MAILBOX      = 0x29000

CAGE_ADDR = [0x0F00_0000, 0x0F10_0000]
NUM_BYTES = 6


class CmsMemory(rim.Slave):
    """CMS register window with the mailbox handshake of PG348."""

    def __init__(self):
        super().__init__(4, 4096)
        self.regs = {
            0x28000: 0x74736574,  # REG_MAP_ID_REG
            0x2830C: 0x1,         # HOST_STATUS2_REG: REG_MAP ready
        }
        self.present    = [True, False]
        self.latency    = 0.0     # time the CMS takes to answer a request
        self.nakLatency = 0.0     # same, for a cage with no module
        self.requests   = []      # (opcode, cage) of every mailbox request
        self.lsioWrites = []      # (cage, data) of every low speed I/O write
        self.failNext   = False   # next register access returns an error
        self.busy       = False
        self.busyUntil  = 0.0

    @staticmethod
    def byte(cage, index):
        return (0x10 * (cage + 1) + index) & 0xFF

    def _request(self):
        opcode = self.regs.get(MAILBOX, 0) >> 24
        cage   = self.regs.get(MAILBOX + 0x4, 0) & 0xF
        error  = 0
        if opcode == 0x0D:    # CMS_OP_READ_MODULE_LOW_SPEED_IO
            self.regs[MAILBOX + 0x8] = 0x01 if self.present[cage] else 0x19
        elif opcode == 0x0E:  # CMS_OP_WRITE_MODULE_LOW_SPEED_IO
            self.lsioWrites.append((cage, self.regs.get(MAILBOX + 0x8, 0)))
        elif opcode == 0x0F:  # CMS_OP_BYTE_READ_MODULE_I2C
            if self.present[cage]:
                self.regs[MAILBOX + 0x14] = self.byte(cage, self.regs.get(MAILBOX + 0x10, 0))
            else:
                error = 0xA   # CMS_HOST_MSG_QSFP_FAIL
        else:
            error = 0x1       # CMS_HOST_MSG_BAD_OPCODE_ERR
        self.regs[HOST_MSG_ERR] = error
        self.requests.append((opcode, cage))
        self.busy      = True
        self.busyUntil = time.monotonic() + (self.nakLatency if error else self.latency)

    def _read(self, addr):
        value = self.regs.get(addr, 0)
        if addr == CONTROL_REG and self.busy:
            # Bit 5 reads back set until the CMS has answered. With no latency the
            # CMS has answered before the host reads the register again, so the
            # proxy must not verify the request write
            if time.monotonic() >= self.busyUntil:
                self.busy = False
            else:
                value |= (1 << 5)
        return value

    def _write(self, addr, value):
        if addr == CONTROL_REG:
            self.regs[addr] = value & ~(1 << 5)
            if value & (1 << 5):
                self._request()
        else:
            self.regs[addr] = value

    def _doTransaction(self, transaction):
        with transaction.lock():
            if self.failNext:
                self.failNext = False
                transaction.error('simulated register access failure')
                return
            addr = transaction.address()
            size = transaction.size()
            if transaction.type() in (rim.Write, rim.Post):
                data = bytearray(size)
                transaction.getData(data, 0)
                for i in range(0, size, 4):
                    self._write(addr + i, int.from_bytes(data[i:i + 4], 'little'))
            else:
                data = bytearray(size)
                for i in range(0, size, 4):
                    data[i:i + 4] = self._read(addr + i).to_bytes(4, 'little')
                transaction.setData(data, 0)
            transaction.done()


class Module(pr.Device):
    """Module I2C bytes, one 32-bit word per byte as the mailbox proxy maps them."""

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        for i in range(NUM_BYTES):
            self.add(pr.RemoteVariable(name=f'Byte[{i}]', offset=(i << 2), bitSize=8, mode='RO'))


@pytest.fixture
def cms_root():
    memory = CmsMemory()
    root = pr.Root(pollEn=False, initRead=False, initWrite=False, timeout=0.5)
    root.add(pcie.CmsSubsystem(name='Cms', memBase=memory, moduleType='QSFP', numCages=2))
    for i in range(2):
        root.Cms.add(Module(name=f'Module[{i}]', offset=CAGE_ADDR[i]))
    try:
        root.start()
        yield root, memory
    finally:
        root.stop()


def waitQueueEmpty(root, timeout=5.0):
    deadline = time.monotonic() + timeout
    while not root.Cms.Mailbox._queue.empty():
        assert time.monotonic() < deadline, 'mailbox queue did not drain'
        time.sleep(0.01)


def test_module_read(cms_root):
    root, memory = cms_root
    assert root.Cms.Module[0].Byte[2].get(read=True) == memory.byte(0, 2)
    assert root.Cms.QsfpLowSpeedIo[0].QSFP_MODPRS_L.get(read=True) == 0
    assert root.Cms.QsfpLowSpeedIo[1].QSFP_MODPRS_L.get(read=True) == 1


def test_absent_module_fails_only_its_own_request(cms_root):
    root, memory = cms_root
    with pytest.raises(rogue.GeneralError, match='RESP: 10'):
        root.Cms.Module[1].Byte[0].get(read=True)

    assert root.Cms.Mailbox._pollThread.is_alive()
    assert root.Cms.Module[0].Byte[0].get(read=True) == memory.byte(0, 0)


def test_request_that_timed_out_in_the_queue_keeps_worker_alive(cms_root):
    root, memory = cms_root
    module = root.Cms.Module[0]

    # Three slow requests are queued ahead of a fourth, which times out waiting
    memory.latency = 0.3
    for i in range(3):
        module.readBlocks(variable=module.Byte[i])
    with pytest.raises(rogue.GeneralError, match='Timeout'):
        module.Byte[3].get(read=True)
    memory.latency = 0.0

    # The worker gets to the timed-out request after the three ahead of it
    waitQueueEmpty(root)
    assert module.Byte[3].get(read=True) == memory.byte(0, 3)
    assert root.Cms.Mailbox._pollThread.is_alive()

    # Three slow requests plus the last read; the timed-out one was never sent
    assert memory.requests.count((0x0F, 0)) == 4
    for i in range(3):
        assert module.Byte[i].get(read=True) == memory.byte(0, i)


def test_register_access_error_inside_worker_keeps_it_alive(cms_root):
    root, memory = cms_root
    memory.failNext = True
    with pytest.raises(rogue.GeneralError, match='CMS mailbox transaction failed'):
        root.Cms.Module[0].Byte[0].get(read=True)

    assert root.Cms.Mailbox._pollThread.is_alive()
    assert root.Cms.Module[0].Byte[0].get(read=True) == memory.byte(0, 0)


def test_requests_queued_behind_absent_module_do_not_hold_up_other_cage(cms_root):
    root, memory = cms_root
    empty, good = root.Cms.Module[1], root.Cms.Module[0]

    # Every block of the empty cage is queued before its first request fails. Hold
    # the mailbox worker while queueing, or its CONTROL_REG polling can keep this
    # thread from queueing the rest until after the failure
    memory.nakLatency = 0.15
    with root.Cms.Mailbox._memLock:
        empty.readBlocks()
    assert good.Byte[0].get(read=True) == memory.byte(0, 0)

    # Only the first request reached the mailbox; the rest were failed unsent
    assert root.Cms.Mailbox._queue.empty()
    assert memory.requests.count((0x0F, 1)) == 1

    # A request made after the failure is sent to the module again
    with pytest.raises(rogue.GeneralError, match='RESP: 10'):
        empty.Byte[0].get(read=True)
    assert memory.requests.count((0x0F, 1)) == 2

    # So a module inserted later is readable without a restart
    memory.present[1] = True
    assert empty.Byte[1].get(read=True) == memory.byte(1, 1)
    assert root.Cms.Mailbox._pollThread.is_alive()


def test_qsfp_reset_sends_low_speed_io_write(cms_root):
    root, memory = cms_root
    lsio = root.Cms.QsfpLowSpeedIo[0]

    # A shadow left by a wrong read: other cage's I/O plus Low Power Mode
    lsio.QSFP_MODPRS_L.set(1, write=False)
    lsio.QSFP_LPMODE.set(1, write=False)
    lsio.QSFP_RESET_L()

    assert memory.requests[-1] == (0x0E, 0)
    assert memory.lsioWrites == [(0, 0x0)]
    assert lsio.QSFP_LPMODE.value() == 0


def test_low_speed_io_write_sends_only_host_driven_bits(cms_root):
    root, memory = cms_root
    lsio = root.Cms.QsfpLowSpeedIo[1]

    assert lsio.QSFP_MODPRS_L.get(read=True) == 1  # block shadow now 0x19
    lsio.QSFP_LPMODE.set(1)

    assert memory.lsioWrites == [(1, 0x3)]


def test_qsfp_lpmode_write_does_not_reset_module(cms_root):
    root, memory = cms_root

    # After the QSFP_RESET_L command the block shadow holds QSFP_RESET_L=0
    lsio = root.Cms.QsfpLowSpeedIo[0]
    lsio.QSFP_RESET_L()
    lsio.QSFP_LPMODE.set(1)
    assert memory.lsioWrites == [(0, 0x0), (0, 0x3)]

    # Same for a block that was never read
    root.Cms.QsfpLowSpeedIo[1].QSFP_LPMODE.set(0)
    assert memory.lsioWrites[-1] == (1, 0x1)
