Integrate axi-pcie-core as a Git Submodule
===========================================

This page covers the bare integration recipe: adding ``axi-pcie-core`` to a
downstream firmware project as a git submodule and wiring it into the ruckus
build system.  For an end-to-end build walkthrough that shows the result in
action, see :doc:`/tutorial/first_build`.

Add the Submodule
-----------------

Add ``axi-pcie-core`` at the conventional path used by SLAC firmware projects:

.. code-block:: bash

   git submodule add https://github.com/slaclab/axi-pcie-core firmware/submodules/axi-pcie-core
   git submodule update --init --recursive

``axi-pcie-core`` has no submodules of its own.  Add ``surf`` and ``ruckus``
as sibling submodules of your project so that they resolve next to it (the
conventional layout is ``firmware/submodules/{axi-pcie-core,surf,ruckus}``):

.. code-block:: bash

   git submodule add https://github.com/slaclab/surf   firmware/submodules/surf
   git submodule add https://github.com/slaclab/ruckus firmware/submodules/ruckus
   git submodule update --init --recursive

Wire it into ruckus.tcl
-----------------------

In your project's board-level ``ruckus.tcl``, source the ruckus environment,
load ``surf``, then load ``axi-pcie-core`` for the target board.  The snippet below follows
the pattern used by existing board targets (see
:repo:`hardware/XilinxKcu1500/ruckus.tcl` for a worked example):

.. code-block:: tcl

   # Load RUCKUS environment and library
   source $::env(RUCKUS_PROC_TCL)

   # Load the surf library (axi-pcie-core does not load it)
   loadRuckusTcl "$::env(TOP_DIR)/submodules/surf"

   # Load axi-pcie-core shared RTL, protocol, and board support
   loadRuckusTcl "$::env(TOP_DIR)/submodules/axi-pcie-core/hardware/<BoardName>"

   # Load your project's top-level RTL into the axi_pcie_core library
   loadSource -lib axi_pcie_core -dir "$::DIR_PATH/rtl"

Replace ``<BoardName>`` with the directory name matching your PCIe carrier
(for example ``XilinxKcu1500``, ``XilinxVariumC1100``, ``XilinxAlveoU200``).
The full list of supported board directory names is in
:doc:`/reference/supported_boards`.

``axi-pcie-core`` does not load ``surf`` itself (``shared/ruckus.tcl`` only
checks its version with ``SubmoduleCheck``), so your project must load
``surf`` before ``axi-pcie-core``.  ruckus defaults ``TOP_DIR`` to two levels
above the target directory, which is ``firmware/`` in the layout above.

The ``axi-pcie-core`` ``loadRuckusTcl`` call chains into
``hardware/<BoardName>/ruckus.tcl``, which in turn sources
``shared/ruckus.tcl`` (:repo:`shared/ruckus.tcl`).  That shared script loads
all board-agnostic RTL (``AxiPcieDma``, ``AxiPcieReg``, ``AxiPcieCrossbar``,
and related modules) into the ``axi_pcie_core`` VHDL library.  Your
project's ``loadSource -lib axi_pcie_core`` line then adds your board-level
wrapper on top.

Submodule Version Locks
-----------------------

:repo:`shared/ruckus.tcl` calls ``SubmoduleCheck`` to enforce minimum versions
of the other SLAC firmware submodules:

- ``surf >= 2.77.0``
- ``ruckus >= 4.33.1``

If your project's pinned submodule revisions do not satisfy these constraints,
the build will exit with an error from ``SubmoduleCheck``.  To bypass the
check during development, set the environment variable
``OVERRIDE_SUBMODULE_LOCKS=1`` before invoking ``make``.  This override is
not recommended for production builds.

See Also
--------

- :doc:`/tutorial/first_build`: end-to-end build walkthrough on
  ``XilinxVariumC1100`` using ``pgp-pcie-apps`` as the downstream consumer
- :doc:`/explanation/board_support`: explanation of the per-board directory
  layout (``hardware/<Board>/ruckus.tcl`` chain, PCIe variant subdirectories,
  DDR/HBM optional modules) and the ruckus integration pattern
