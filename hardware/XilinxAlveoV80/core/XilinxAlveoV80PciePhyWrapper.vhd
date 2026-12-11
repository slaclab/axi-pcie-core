-------------------------------------------------------------------------------
-- Company    : SLAC National Accelerator Laboratory
-------------------------------------------------------------------------------
-- Description: Wrapper for AXI PCIe Core
-------------------------------------------------------------------------------
-- This file is part of 'axi-pcie-core'.
-- It is subject to the license terms in the LICENSE.txt file found in the
-- top-level directory of this distribution and at:
--    https://confluence.slac.stanford.edu/display/ppareg/LICENSE.html.
-- No part of 'axi-pcie-core', including this file,
-- may be copied, modified, propagated, or distributed except according to
-- the terms contained in the LICENSE.txt file.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;

library surf;
use surf.StdRtlPkg.all;
use surf.AxiPkg.all;
use surf.AxiLitePkg.all;

library axi_pcie_core;
use axi_pcie_core.AxiPciePkg.all;
use axi_pcie_core.XilinxAlveoV80CpmManagerPkg.all;

library unisim;
use unisim.vcomponents.all;

entity XilinxAlveoV80PciePhyWrapper is
   generic (
      TPD_G : time := 1 ns);
   port (
      -- AXI4 Interfaces
      axiClk         : out   sl;
      axiRst         : out   sl;
      dmaReadMaster  : in    AxiReadMasterType;
      dmaReadSlave   : out   AxiReadSlaveType;
      dmaWriteMaster : in    AxiWriteMasterType;
      dmaWriteSlave  : out   AxiWriteSlaveType;
      regReadMaster  : out   AxiReadMasterType;
      regReadSlave   : in    AxiReadSlaveType;
      regWriteMaster : out   AxiWriteMasterType;
      regWriteSlave  : in    AxiWriteSlaveType;
      phyReadMaster  : in    AxiLiteReadMasterType;
      phyReadSlave   : out   AxiLiteReadSlaveType  := AXI_LITE_READ_SLAVE_EMPTY_OK_C;
      phyWriteMaster : in    AxiLiteWriteMasterType;
      phyWriteSlave  : out   AxiLiteWriteSlaveType := AXI_LITE_WRITE_SLAVE_EMPTY_OK_C;
      -- Interrupt Interface
      dmaIrq         : in    sl;
      -- PS DDR Ports
      psDdrDq        : inout slv(71 downto 0);
      psDdrDqsT      : inout slv(8 downto 0);
      psDdrDqsC      : inout slv(8 downto 0);
      psDdrAdr       : out   slv(16 downto 0);
      psDdrBa        : out   slv(1 downto 0);
      psDdrBg        : out   slv(0 to 0);
      psDdrActN      : out   slv(0 to 0);
      psDdrResetN    : out   slv(0 to 0);
      psDdrCkT       : out   slv(0 to 0);
      psDdrCkC       : out   slv(0 to 0);
      psDdrCke       : out   slv(0 to 0);
      psDdrCsN       : out   slv(0 to 0);
      psDdrDmN       : inout slv(8 downto 0);
      psDdrOdt       : out   slv(0 to 0);
      psDdrClkP      : in    slv(0 to 0);
      psDdrClkN      : in    slv(0 to 0);
      -- PCIe Ports
      pciRefClkP     : in    sl;
      pciRefClkN     : in    sl;
      pciRxP         : in    slv(7 downto 0);
      pciRxN         : in    slv(7 downto 0);
      pciTxP         : out   slv(7 downto 0);
      pciTxN         : out   slv(7 downto 0));
end XilinxAlveoV80PciePhyWrapper;

architecture mapping of XilinxAlveoV80PciePhyWrapper is

   component XilinxAlveoV80PcieBlockDesign is
      port (
         psDDR_dq           : inout std_logic_vector (71 downto 0);
         psDDR_dqs_t        : inout std_logic_vector (8 downto 0);
         psDDR_dqs_c        : inout std_logic_vector (8 downto 0);
         psDDR_adr          : out   std_logic_vector (16 downto 0);
         psDDR_ba           : out   std_logic_vector (1 downto 0);
         psDDR_bg           : out   std_logic_vector (0 to 0);
         psDDR_act_n        : out   std_logic_vector (0 to 0);
         psDDR_reset_n      : out   std_logic_vector (0 to 0);
         psDDR_ck_t         : out   std_logic_vector (0 to 0);
         psDDR_ck_c         : out   std_logic_vector (0 to 0);
         psDDR_cke          : out   std_logic_vector (0 to 0);
         psDDR_cs_n         : out   std_logic_vector (0 to 0);
         psDDR_dm_n         : inout std_logic_vector (8 downto 0);
         psDDR_odt          : out   std_logic_vector (0 to 0);
         psDdrClk_clk_p     : in    std_logic_vector (0 to 0);
         psDdrClk_clk_n     : in    std_logic_vector (0 to 0);
         gtPcieRefClk_clk_n : in    std_logic;
         gtPcieRefClk_clk_p : in    std_logic;
         gtPcie_grx_n       : in    std_logic_vector (7 downto 0);
         gtPcie_gtx_n       : out   std_logic_vector (7 downto 0);
         gtPcie_grx_p       : in    std_logic_vector (7 downto 0);
         gtPcie_gtx_p       : out   std_logic_vector (7 downto 0);
         sAxi_awid          : in    std_logic_vector (3 downto 0);
         sAxi_awaddr        : in    std_logic_vector (63 downto 0);
         sAxi_awlen         : in    std_logic_vector (7 downto 0);
         sAxi_awsize        : in    std_logic_vector (2 downto 0);
         sAxi_awburst       : in    std_logic_vector (1 downto 0);
         sAxi_awlock        : in    std_logic_vector (0 to 0);
         sAxi_awcache       : in    std_logic_vector (3 downto 0);
         sAxi_awprot        : in    std_logic_vector (2 downto 0);
         sAxi_awregion      : in    std_logic_vector (3 downto 0);
         sAxi_awqos         : in    std_logic_vector (3 downto 0);
         sAxi_awvalid       : in    std_logic_vector (0 to 0);
         sAxi_awready       : out   std_logic_vector (0 to 0);
         sAxi_wdata         : in    std_logic_vector (511 downto 0);
         sAxi_wstrb         : in    std_logic_vector (63 downto 0);
         sAxi_wlast         : in    std_logic_vector (0 to 0);
         sAxi_wvalid        : in    std_logic_vector (0 to 0);
         sAxi_wready        : out   std_logic_vector (0 to 0);
         sAxi_bid           : out   std_logic_vector (3 downto 0);
         sAxi_bresp         : out   std_logic_vector (1 downto 0);
         sAxi_bvalid        : out   std_logic_vector (0 to 0);
         sAxi_bready        : in    std_logic_vector (0 to 0);
         sAxi_arid          : in    std_logic_vector (3 downto 0);
         sAxi_araddr        : in    std_logic_vector (63 downto 0);
         sAxi_arlen         : in    std_logic_vector (7 downto 0);
         sAxi_arsize        : in    std_logic_vector (2 downto 0);
         sAxi_arburst       : in    std_logic_vector (1 downto 0);
         sAxi_arlock        : in    std_logic_vector (0 to 0);
         sAxi_arcache       : in    std_logic_vector (3 downto 0);
         sAxi_arprot        : in    std_logic_vector (2 downto 0);
         sAxi_arregion      : in    std_logic_vector (3 downto 0);
         sAxi_arqos         : in    std_logic_vector (3 downto 0);
         sAxi_arvalid       : in    std_logic_vector (0 to 0);
         sAxi_arready       : out   std_logic_vector (0 to 0);
         sAxi_rid           : out   std_logic_vector (3 downto 0);
         sAxi_rdata         : out   std_logic_vector (511 downto 0);
         sAxi_rresp         : out   std_logic_vector (1 downto 0);
         sAxi_rlast         : out   std_logic_vector (0 to 0);
         sAxi_rvalid        : out   std_logic_vector (0 to 0);
         sAxi_rready        : in    std_logic_vector (0 to 0);
         mAxi_awid          : out   std_logic_vector (15 downto 0);
         mAxi_awaddr        : out   std_logic_vector (63 downto 0);
         mAxi_awlen         : out   std_logic_vector (7 downto 0);
         mAxi_awsize        : out   std_logic_vector (2 downto 0);
         mAxi_awburst       : out   std_logic_vector (1 downto 0);
         mAxi_awlock        : out   std_logic_vector (0 to 0);
         mAxi_awcache       : out   std_logic_vector (3 downto 0);
         mAxi_awprot        : out   std_logic_vector (2 downto 0);
         mAxi_awregion      : out   std_logic_vector (3 downto 0);
         mAxi_awqos         : out   std_logic_vector (3 downto 0);
         mAxi_awuser        : out   std_logic_vector (31 downto 0);
         mAxi_awvalid       : out   std_logic_vector (0 to 0);
         mAxi_awready       : in    std_logic_vector (0 to 0);
         mAxi_wdata         : out   std_logic_vector (511 downto 0);
         mAxi_wstrb         : out   std_logic_vector (63 downto 0);
         mAxi_wlast         : out   std_logic_vector (0 to 0);
         mAxi_wvalid        : out   std_logic_vector (0 to 0);
         mAxi_wready        : in    std_logic_vector (0 to 0);
         mAxi_bid           : in    std_logic_vector (15 downto 0);
         mAxi_bresp         : in    std_logic_vector (1 downto 0);
         mAxi_bvalid        : in    std_logic_vector (0 to 0);
         mAxi_bready        : out   std_logic_vector (0 to 0);
         mAxi_arid          : out   std_logic_vector (15 downto 0);
         mAxi_araddr        : out   std_logic_vector (63 downto 0);
         mAxi_arlen         : out   std_logic_vector (7 downto 0);
         mAxi_arsize        : out   std_logic_vector (2 downto 0);
         mAxi_arburst       : out   std_logic_vector (1 downto 0);
         mAxi_arlock        : out   std_logic_vector (0 to 0);
         mAxi_arcache       : out   std_logic_vector (3 downto 0);
         mAxi_arprot        : out   std_logic_vector (2 downto 0);
         mAxi_arregion      : out   std_logic_vector (3 downto 0);
         mAxi_arqos         : out   std_logic_vector (3 downto 0);
         mAxi_aruser        : out   std_logic_vector (31 downto 0);
         mAxi_arvalid       : out   std_logic_vector (0 to 0);
         mAxi_arready       : in    std_logic_vector (0 to 0);
         mAxi_rid           : in    std_logic_vector (15 downto 0);
         mAxi_rdata         : in    std_logic_vector (511 downto 0);
         mAxi_rresp         : in    std_logic_vector (1 downto 0);
         mAxi_rlast         : in    std_logic_vector (0 to 0);
         mAxi_rvalid        : in    std_logic_vector (0 to 0);
         mAxi_rready        : out   std_logic_vector (0 to 0);
         mAxi_buser         : in    std_logic;
         mAxi_ruser         : in    std_logic_vector (127 downto 0);
         mAxi_wid           : out   std_logic_vector (15 downto 0);
         mAxi_wuser         : out   std_logic_vector (127 downto 0);
         -- sAxiLpd_awaddr/sAxiLpd_araddr are 64 bits wide on the block design,
         -- although XilinxAlveoV80PcieBlockDesign.tcl creates sAxiLpd with
         -- CONFIG.ADDR_WIDTH {32}. ADDR_WIDTH only sizes the sAxiLpd address
         -- space (4G). The pin width is propagated from the connected pin,
         -- axi_noc_0/S01_AXI, which has a 64-bit address.
         -- The width that gets built is the AWADDR/ARADDR "left"/"right" entry
         -- in interface_ports.sAxiLpd.port_maps of
         -- XilinxAlveoV80PcieBlockDesign.bd (the file ruckus.tcl loads).
         -- Check that entry, not CONFIG.ADDR_WIDTH, before changing this width.
         sAxiLpd_awaddr     : in    std_logic_vector (63 downto 0);
         sAxiLpd_awregion   : in    std_logic_vector (3 downto 0);
         sAxiLpd_awlen      : in    std_logic_vector (7 downto 0);
         sAxiLpd_awsize     : in    std_logic_vector (2 downto 0);
         sAxiLpd_awburst    : in    std_logic_vector (1 downto 0);
         sAxiLpd_awlock     : in    std_logic;
         sAxiLpd_awcache    : in    std_logic_vector (3 downto 0);
         sAxiLpd_awprot     : in    std_logic_vector (2 downto 0);
         sAxiLpd_awqos      : in    std_logic_vector (3 downto 0);
         sAxiLpd_awvalid    : in    std_logic;
         sAxiLpd_awready    : out   std_logic;
         sAxiLpd_wdata      : in    std_logic_vector (31 downto 0);
         sAxiLpd_wstrb      : in    std_logic_vector (3 downto 0);
         sAxiLpd_wlast      : in    std_logic;
         sAxiLpd_wvalid     : in    std_logic;
         sAxiLpd_wready     : out   std_logic;
         sAxiLpd_bresp      : out   std_logic_vector (1 downto 0);
         sAxiLpd_bvalid     : out   std_logic;
         sAxiLpd_bready     : in    std_logic;
         sAxiLpd_araddr     : in    std_logic_vector (63 downto 0);
         sAxiLpd_arregion   : in    std_logic_vector (3 downto 0);
         sAxiLpd_arlen      : in    std_logic_vector (7 downto 0);
         sAxiLpd_arsize     : in    std_logic_vector (2 downto 0);
         sAxiLpd_arburst    : in    std_logic_vector (1 downto 0);
         sAxiLpd_arlock     : in    std_logic;
         sAxiLpd_arcache    : in    std_logic_vector (3 downto 0);
         sAxiLpd_arprot     : in    std_logic_vector (2 downto 0);
         sAxiLpd_arqos      : in    std_logic_vector (3 downto 0);
         sAxiLpd_arvalid    : in    std_logic;
         sAxiLpd_arready    : out   std_logic;
         sAxiLpd_rdata      : out   std_logic_vector (31 downto 0);
         sAxiLpd_rresp      : out   std_logic_vector (1 downto 0);
         sAxiLpd_rlast      : out   std_logic;
         sAxiLpd_rvalid     : out   std_logic;
         sAxiLpd_rready     : in    std_logic;
         dmaClk             : in    std_logic;
         plRstN             : out   std_logic;
         plRefClk           : out   std_logic;
         dmaRstN            : in    std_logic;
         pciRstN            : out   std_logic
         );
   end component;

   signal clk     : sl;
   signal rstL    : sl;
   signal plRstN  : sl;
   signal pciRstN : sl;
   signal cmbRstN : sl;

   -- PL AXI-Lite master that writes the CPM5_DMA1 TX_IRQ_CSR to generate the MSI
   signal msiWriteMaster : AxiLiteWriteMasterType;
   signal msiWriteSlave  : AxiLiteWriteSlaveType := AXI_LITE_WRITE_SLAVE_INIT_C;
   signal msiReadMaster  : AxiLiteReadMasterType;
   signal msiReadSlave   : AxiLiteReadSlaveType  := AXI_LITE_READ_SLAVE_INIT_C;

   signal hostAccess : sl := '0';

   signal regIntReadMaster  : AxiReadMasterType;
   signal regIntReadSlave   : AxiReadSlaveType;
   signal regIntWriteMaster : AxiWriteMasterType;
   signal regIntWriteSlave  : AxiWriteSlaveType;

begin

   axiClk <= clk;
   U_Rst : entity surf.RstPipeline
      generic map (
         TPD_G     => TPD_G,
         INV_RST_G => true)
      port map (
         clk    => clk,
         rstIn  => rstL,
         rstOut => axiRst);

   -------------------------------------------------------------------------
   -- PL CPM5 manager: a payload-agnostic engine (XilinxAlveoV80CpmManager) that,
   -- on the first host register access, replays the STARTUP_WRITES_G list below,
   -- then services DMA interrupts by writing TX_IRQ_CSR (0xFCEA0E7C) to raise the
   -- PCIe TX MSI directly (replacing the defective CPM5 bridge1 usr_irq_req /
   -- usr_irq_ack handshake).
   --
   -- STARTUP_WRITES_G is composed here, where the meaning lives:
   --   1) NOC_CACHE_CONF_C : set the CPM5 NoC AxCACHE behavior on the PCIe BAR2 ->
   --      NOC_PMC_AXI_0 path.
   --   2) the flattened default BDF address-translation table (identity mapping).
   -- They are applied in this order (NoC cache config first, then BDF).
   --
   -- NOTE: the NOC_CACHE_CONF_C values are specific to the current PCIe BAR2
   -- aperture / steering in the block design. If BAR2 changes, those register
   -- writes must be updated to match (see XilinxAlveoV80CpmManagerPkg).
   -------------------------------------------------------------------------
   U_CpmManager : entity axi_pcie_core.XilinxAlveoV80CpmManager
      generic map (
         TPD_G            => TPD_G,
         STARTUP_WRITES_G => NOC_CACHE_CONF_C & genBdfWrites(CPM_BDF_TABLE_BASE_C, CPM_BDF_TABLE_DEFAULT_C))
      port map (
         -- Clock and Reset
         clk             => clk,
         rstL            => rstL,
         -- Interrupt Interface
         dmaIrq          => dmaIrq,
         -- Status
         startupDone     => open,
         hostAccess      => hostAccess,
         -- AXI-Lite Master (routed to the CPM5 registers via sAxiLpd -> NoC)
         axilWriteMaster => msiWriteMaster,
         axilWriteSlave  => msiWriteSlave,
         axilReadMaster  => msiReadMaster,
         axilReadSlave   => msiReadSlave);

   U_PwrUpRst : entity surf.PwrUpRst
      generic map(
         TPD_G          => TPD_G,
         IN_POLARITY_G  => '0',                          -- Active LOW reset
         OUT_POLARITY_G => '0',                          -- Active LOW reset
         DURATION_G     => getTimeRatio(250.0E+6, 100.0))  -- 10 ms reset (250e6/100 = 2.5e6 cycles)
      port map(
         clk    => clk,
         arst   => cmbRstN,
         rstOut => rstL);

   -- Route signals to get an internal copy
   regReadMaster    <= regIntReadMaster;
   regIntReadSlave  <= regReadSlave;
   regWriteMaster   <= regIntWriteMaster;
   regIntWriteSlave <= regWriteSlave;

   hostAccess <= regIntWriteMaster.awvalid or regIntReadMaster.arvalid;

   -- Combine PL and PCIe resets
   cmbRstN <= pciRstN and plRstN;

   -------------------
   -- AXI PCIe IP Core
   -------------------
   U_AxiPcie : XilinxAlveoV80PcieBlockDesign
      port map (
         -- Clocks and Resets
         dmaClk             => clk,
         dmaRstN            => plRstN,
         plRefClk           => clk,
         plRstN             => plRstN,
         pciRstN            => pciRstN,
         -- PL CPM5 manager port (axi_noc_0/S01_AXI -> cips/NOC_PMC_AXI_0 -> CPM5 registers)
         -- AXI-Lite master mapped onto the AXI4 slave (single-beat 32-bit).
         -- The block design address pins are 64 bits (see the component
         -- declaration), so awaddr/araddr(63 downto 32) are tied to zero.
         sAxiLpd_awaddr(31 downto 0)  => msiWriteMaster.awaddr(31 downto 0),
         sAxiLpd_awaddr(63 downto 32) => (others => '0'),
         sAxiLpd_awregion             => (others => '0'),
         sAxiLpd_awlen      => (others => '0'),  -- single beat
         sAxiLpd_awsize     => "010",            -- 4 bytes
         sAxiLpd_awburst    => "01",             -- INCR
         sAxiLpd_awlock     => '0',
         sAxiLpd_awcache    => "0000",           -- device non-bufferable, same as the removed axcache_const tie-off
         sAxiLpd_awprot     => msiWriteMaster.awprot,
         sAxiLpd_awqos      => (others => '0'),
         sAxiLpd_awvalid    => msiWriteMaster.awvalid,
         sAxiLpd_awready    => msiWriteSlave.awready,
         sAxiLpd_wdata      => msiWriteMaster.wdata(31 downto 0),
         sAxiLpd_wstrb      => msiWriteMaster.wstrb(3 downto 0),
         sAxiLpd_wlast      => '1',              -- single beat
         sAxiLpd_wvalid     => msiWriteMaster.wvalid,
         sAxiLpd_wready     => msiWriteSlave.wready,
         sAxiLpd_bresp      => msiWriteSlave.bresp,
         sAxiLpd_bvalid     => msiWriteSlave.bvalid,
         sAxiLpd_bready     => msiWriteMaster.bready,
         sAxiLpd_araddr(31 downto 0)  => msiReadMaster.araddr(31 downto 0),
         sAxiLpd_araddr(63 downto 32) => (others => '0'),
         sAxiLpd_arregion             => (others => '0'),
         sAxiLpd_arlen      => (others => '0'),
         sAxiLpd_arsize     => "010",
         sAxiLpd_arburst    => "01",
         sAxiLpd_arlock     => '0',
         sAxiLpd_arcache    => "0000",           -- device non-bufferable, same as the removed axcache_const tie-off
         sAxiLpd_arprot     => msiReadMaster.arprot,
         sAxiLpd_arqos      => (others => '0'),
         sAxiLpd_arvalid    => msiReadMaster.arvalid,
         sAxiLpd_arready    => msiReadSlave.arready,
         sAxiLpd_rdata      => msiReadSlave.rdata(31 downto 0),
         sAxiLpd_rresp      => msiReadSlave.rresp,
         sAxiLpd_rlast      => open,
         sAxiLpd_rvalid     => msiReadSlave.rvalid,
         sAxiLpd_rready     => msiReadMaster.rready,
         -- PCIe PHY Interface
         gtPcieRefClk_clk_p => pciRefClkP,
         gtPcieRefClk_clk_n => pciRefClkN,
         gtPcie_grx_p       => pciRxP,
         gtPcie_grx_n       => pciRxN,
         gtPcie_gtx_p       => pciTxP,
         gtPcie_gtx_n       => pciTxN,
         -- Master AXI4 Interface
         mAxi_awid          => regIntWriteMaster.awid(15 downto 0),
         mAxi_awaddr        => regIntWriteMaster.awaddr(AXI_PCIE_CONFIG_C.ADDR_WIDTH_C-1 downto 0),
         mAxi_awlen         => regIntWriteMaster.awlen(AXI_PCIE_CONFIG_C.LEN_BITS_C-1 downto 0),
         mAxi_awsize        => regIntWriteMaster.awsize(2 downto 0),
         mAxi_awburst       => regIntWriteMaster.awburst(1 downto 0),
         mAxi_awlock(0)     => regIntWriteMaster.awlock(0),
         mAxi_awcache       => regIntWriteMaster.awcache,
         mAxi_awprot        => regIntWriteMaster.awprot,
         mAxi_awregion      => regIntWriteMaster.awregion(3 downto 0),
         mAxi_awqos         => regIntWriteMaster.awqos(3 downto 0),
         mAxi_awuser        => open,
         mAxi_awvalid(0)    => regIntWriteMaster.awvalid,
         mAxi_awready(0)    => regIntWriteSlave.awready,
         mAxi_wdata         => regIntWriteMaster.wdata(8*AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         mAxi_wstrb         => regIntWriteMaster.wstrb(AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         mAxi_wlast(0)      => regIntWriteMaster.wlast,
         mAxi_wvalid(0)     => regIntWriteMaster.wvalid,
         mAxi_wready(0)     => regIntWriteSlave.wready,
         mAxi_bid           => regIntWriteSlave.bid(15 downto 0),
         mAxi_bresp         => AXI_RESP_OK_C,  -- Always respond OK
         mAxi_bvalid(0)     => regIntWriteSlave.bvalid,
         mAxi_bready(0)     => regIntWriteMaster.bready,
         mAxi_arid          => regIntReadMaster.arid(15 downto 0),
         mAxi_araddr        => regIntReadMaster.araddr(AXI_PCIE_CONFIG_C.ADDR_WIDTH_C-1 downto 0),
         mAxi_arlen         => regIntReadMaster.arlen(AXI_PCIE_CONFIG_C.LEN_BITS_C-1 downto 0),
         mAxi_arsize        => regIntReadMaster.arsize(2 downto 0),
         mAxi_arburst       => regIntReadMaster.arburst(1 downto 0),
         mAxi_arlock(0)     => regIntReadMaster.arlock(0),
         mAxi_arcache       => regIntReadMaster.arcache,
         mAxi_arprot        => regIntReadMaster.arprot,
         mAxi_arregion      => regIntReadMaster.arregion(3 downto 0),
         mAxi_arqos         => regIntReadMaster.arqos(3 downto 0),
         mAxi_aruser        => open,
         mAxi_arvalid(0)    => regIntReadMaster.arvalid,
         mAxi_arready(0)    => regIntReadSlave.arready,
         mAxi_rid           => regIntReadSlave.rid(15 downto 0),
         mAxi_rdata         => regIntReadSlave.rdata(8*AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         mAxi_rresp         => AXI_RESP_OK_C,  -- Always respond OK
         mAxi_rlast(0)      => regIntReadSlave.rlast,
         mAxi_rvalid(0)     => regIntReadSlave.rvalid,
         mAxi_rready(0)     => regIntReadMaster.rready,
         maxi_buser         => '0',
         maxi_ruser         => (others => '0'),
         mAxi_wid           => open,
         mAxi_wuser         => open,
         -- PS DDR Interface
         psDDR_dq           => psDdrDq,
         psDDR_dqs_t        => psDdrDqsT,
         psDDR_dqs_c        => psDdrDqsC,
         psDDR_adr          => psDdrAdr,
         psDDR_ba           => psDdrBa,
         psDDR_bg           => psDdrBg,
         psDDR_act_n        => psDdrActN,
         psDDR_reset_n      => psDdrResetN,
         psDDR_ck_t         => psDdrCkT,
         psDDR_ck_c         => psDdrCkC,
         psDDR_cke          => psDdrCke,
         psDDR_cs_n         => psDdrCsN,
         psDDR_dm_n         => psDdrDmN,
         psDDR_odt          => psDdrOdt,
         psDdrClk_clk_p     => psDdrClkP,
         psDdrClk_clk_n     => psDdrClkN,
         -- Slave AXI4 Interface
         sAxi_awid          => dmaWriteMaster.awid(AXI_PCIE_CONFIG_C.ID_BITS_C-1 downto 0),
         sAxi_awaddr        => dmaWriteMaster.awaddr(AXI_PCIE_CONFIG_C.ADDR_WIDTH_C-1 downto 0),
         sAxi_awregion      => dmaWriteMaster.awregion,
         sAxi_awlen         => dmaWriteMaster.awlen(AXI_PCIE_CONFIG_C.LEN_BITS_C-1 downto 0),
         sAxi_awsize        => dmaWriteMaster.awsize(2 downto 0),
         sAxi_awburst       => dmaWriteMaster.awburst(1 downto 0),
         sAxi_awvalid(0)    => dmaWriteMaster.awvalid,
         sAxi_awready(0)    => dmaWriteSlave.awready,
         sAxi_wdata         => dmaWriteMaster.wdata(8*AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         sAxi_wstrb         => dmaWriteMaster.wstrb(AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         sAxi_wlast(0)      => dmaWriteMaster.wlast,
         sAxi_wvalid(0)     => dmaWriteMaster.wvalid,
         sAxi_wready(0)     => dmaWriteSlave.wready,
         sAxi_bid           => dmaWriteSlave.bid(AXI_PCIE_CONFIG_C.ID_BITS_C-1 downto 0),
         sAxi_bresp         => dmaWriteSlave.bresp(1 downto 0),
         sAxi_bvalid(0)     => dmaWriteSlave.bvalid,
         sAxi_bready(0)     => dmaWriteMaster.bready,
         sAxi_arid          => dmaReadMaster.arid(AXI_PCIE_CONFIG_C.ID_BITS_C-1 downto 0),
         sAxi_araddr        => dmaReadMaster.araddr(AXI_PCIE_CONFIG_C.ADDR_WIDTH_C-1 downto 0),
         sAxi_arregion      => dmaReadMaster.arregion,
         sAxi_arlen         => dmaReadMaster.arlen(AXI_PCIE_CONFIG_C.LEN_BITS_C-1 downto 0),
         sAxi_arsize        => dmaReadMaster.arsize(2 downto 0),
         sAxi_arburst       => dmaReadMaster.arburst(1 downto 0),
         sAxi_arvalid(0)    => dmaReadMaster.arvalid,
         sAxi_arready(0)    => dmaReadSlave.arready,
         sAxi_rid           => dmaReadSlave.rid(AXI_PCIE_CONFIG_C.ID_BITS_C-1 downto 0),
         sAxi_rdata         => dmaReadSlave.rdata(8*AXI_PCIE_CONFIG_C.DATA_BYTES_C-1 downto 0),
         sAxi_rresp         => dmaReadSlave.rresp(1 downto 0),
         sAxi_rlast(0)      => dmaReadSlave.rlast,
         sAxi_rvalid(0)     => dmaReadSlave.rvalid,
         sAxi_rready(0)     => dmaReadMaster.rready,
         sAxi_arcache       => dmaReadMaster.arcache(3 downto 0),
         sAxi_arlock(0)     => dmaReadMaster.arlock(0),
         sAxi_arprot        => dmaReadMaster.arprot(2 downto 0),
         sAxi_arqos         => dmaReadMaster.arqos(3 downto 0),
         sAxi_awcache       => dmaWriteMaster.awcache(3 downto 0),
         sAxi_awlock(0)     => dmaWriteMaster.awlock(0),
         sAxi_awprot        => dmaWriteMaster.awprot(2 downto 0),
         sAxi_awqos         => dmaWriteMaster.awqos(3 downto 0));

end mapping;
