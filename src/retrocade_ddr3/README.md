DDR3 fit test (Dec 25 2026, step 1b of the Retrocade DDR3 controller plan). Not a working core.

- ddr3_controller.v: nand2mario/ddr3-tang-primer-20k, Apache-2.0 (LICENSE-ddr3-tang-primer-20k), unchanged
  (commit a6d866d of that repository).
- ddr3_rpll.v: its rPLL, 27 MHz in; only the module name is changed (Gowin_rPLL_ddr3).
- sdram_snes_ddr3.v: wrapper with the port list of sdram_snes (src/sdram_cl2_3ch.v) so snestang_top.v
  keeps its connections; maps the memory ports onto the DDR3 controller and holds a ~1,500 element
  placeholder for the planned multi-port controller. Reads and writes are word-wide and the channel
  priorities are a plain round robin, so it does not meet the SNES schedule yet.
- snestang.cst: carrier SDRAM pins removed, DDR3 pins from tang20k.cst added.
Build: gw_sh build.tcl retrocade_ddr3
