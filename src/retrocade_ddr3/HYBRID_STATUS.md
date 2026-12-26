# SNES on Retrocade DDR3: hybrid status (Dec 25 2026)

Branch `feature/ddr3-hybrid`. ROM, WRAM, BSRAM go to the Tang Primer 20K module DDR3 (nand2mario controller + a
4-channel round-robin wrapper, byte enables through DM). ARAM and VRAM stay on the carrier SDRAM (unchanged
`sdram_snes`). The SNES core is frozen through `snes_enable` while a DDR3 read is outstanding.
Build: `gw_sh build.tcl retrocade_ddr3`, 17.5k logic (85%), timing met.

## Found and fixed on hardware
- The Companion ROM loader ignores `dout_ready` (companion.v). DDR3 writes ack slower than SDRAM, so about a third of
  the bytes were dropped (last word written 0x2ABF instead of 0x3FFF). Fixed with a 256-word FIFO between the loader
  and DDR3; `loaded` waits until the FIFO is empty.
- WRAM/BSRAM writes arriving while the previous DDR3 request is open would be dropped: the core now stalls on them.

## Open: DDR3 reads are not reliable in this build
- After the loader fix the CPU does fetch the reset vector (word 0x3FFE) but reads 0x0000 instead of 0x8000.
- A built-in self test (256 words, pattern write then read, shown as boxes on the HDMI picture) shows bit errors in
  the low data byte only; the set of bad bits and the read calibration (RCLKSEL 3 vs 0/1) change from build to build
  and boot to boot. The same controller, byte-enable change included, passes 4 MB x 3 patterns in the standalone
  baseline (`retrocade-ddr3` repo) on the same board today. So the controller and DM change are fine; the read
  capture is marginal in this design (placement, clocking or noise from the SDRAM/SNES PLL).
- Tried: timing relation pclk/fclk4 in the SDC (no change).
- Ideas: constrain/lock the IDES8_MEM and OSER8_MEM placement as in the baseline, move the SNES PLL away from
  PLL_L[0] side, check whether idling the SDRAM changes the result, try DDR3-800 with slower pclk (75 MHz), look at
  the read calibration sweep (print the windows).

## Update (Dec 25, evening): read sweep build, first picture
- Added a read-phase override (`rc_ovr/rc_pos/rc_sel`) to the controller and a 32-setting sweep to the self test
  (boxes: rows 3-4 on the overlay, green = zero errors at that {rclkpos,rclksel}).
- Result on the board: all 32 settings pass, the calibrated run passes (errors 0, g0=5A3C, g1=5B3D), rclksel=0 rclkpos=1.
  So the read window is wide in this build; the earlier failing builds were a placement/boot-dependent marginal
  capture that came and went with the build (same RTL logic, different placement). No RTL fix for it found yet,
  the sweep and overlay stay in as a check.
- HelloWorld.sfc now boots to a picture: the PPU renders a cyan backdrop with changing garbage tiles, so the CPU runs real code from DDR3 ROM
  but video/tile data is wrong. Suspect: stopping the whole core with `snes_enable` while the unchanged `sdram_snes`
  (ARAM/VRAM on the carrier SDRAM) has requests in flight, so fixed-latency read data is lost or sampled in the wrong cycle.
- Next ideas: only stall at points where no ARAM/VRAM request is outstanding, or give ARAM/VRAM handshake-aware data; check WRAM
  (DDR3) write/read ordering; compare against the stock Retrocade build frame by frame.

## Update 2 (Dec 25, late): runtime eye training fixes the DDR3 reads
- Same RTL gave good reads in one build and a stuck low-byte data bit (DQ1) in the next four, and the read-phase sweep
  (rclksel/rclkpos) did not change anything: those only gate DQS, not the capture phase. So the capture eye sits near
  one edge on this board and moves with placement.
- Fix: `dll_off` input on the controller (added to the DLL step that feeds the DQS blocks). At boot the wrapper writes and
  reads back 256 words at 32 offsets (-32..+30 steps of ~0.025 ns), finds the longest passing run and uses its centre
  (`final_off`, shown in row 8 high byte). Boot self test, then continuous live read-back while the core runs
  (row 3: error count, 0 means clean).
- Result on the board (build 17): self test clean, live error count 0 while the core runs, picture appears.
- STA note: `dqs_hold` -> DQS HOLD shows -2.6 ns because the SDC relates pclk and fclk4; the baseline had them async.
  Not the cause (same value in a good and bad build).
- Still open: HelloWorld renders garbage (glyph-like noise with the registered stall, sparse red/green objects with a
  combinational stall, build 18). CPU runs real code from DDR3, so the remaining fault is in how the stalled core talks to
  ROM/WRAM/BSRAM data or to the unchanged ARAM/VRAM SDRAM. Next: compare ROM reads against a known pattern while the core
  runs (done: live check reads clean), then check WRAM byte writes and the SDRAM channel timing under `snes_enable` gating.

## Update 3 (Dec 26, early morning): why the picture is wrong, and what to do
- Placement lottery: with identical RTL, builds differ in DDR3 read capture AND in whether DDR3 calibration completes at all
  (build 22 never became ready: the ESP then reports "FPGA not ready" and Wi-Fi drops). The training sweep helped some builds
  (17), not others. Build 17's binary is kept as a fixed reference: ddr3fit-results/hyb_train_build17.bin (outside git).
- DDR3 side verified on hardware (build 17/19): byte-masked writes (DM) correct, 256-word self test clean, live read-back clean.
- Rings.sfc and HelloWorld.sfc both render noise on the hybrid, so graphics are wrong in general, not one ROM.
- Control experiment on the STOCK Retrocade build (no DDR3) with `STALL_TEST` (random 8-14 mclk freezes of `snes_enable`,
  about 1 per 64 mclk): picture breaks (black, then faint noise with even-length freezes). So freezing the core with ENABLE is not
  transparent to this design; `clkref` of the carrier-SDRAM controller is DOT_CLK_CE, which stops during a freeze, and ARAM/VRAM
  use a fixed 8-fast-clock frame with fixed data return cycles.
- Consequence: the stall-the-core approach needs a different answer. Options: (1) meet the fixed latency instead (ROM prefetch:
  fetches are mostly sequential; keep WRAM/BSRAM/ARAM/VRAM on the carrier SDRAM, DDR3 only for large ROM), (2) freeze only at
  frame-aligned moments, (3) run the SNES clock slower.
- Recovery trick when the board drops off Wi-Fi: pulse DTR/RTS on the ESP USB serial port (COM10) to reset the ESP, then
  flash within ~10 s, before the ESP gives up on a missing FPGA core.

## Update 4 (Dec 25 2026): no-freeze experiment

Config flags `WRAM_SD` + `NO_STALL` (ROM/BSRAM on DDR3, WRAM/ARAM/VRAM on carrier SDRAM, core never frozen):
build 23 calibrates and boots (self-test rows clean), but HelloWorld gives a black picture.
Freezing the core is not transparent (STALL_TEST control on the stock design also breaks the picture),
and without freezing the DDR3 request path (~250-320 ns: mclk reg, 2FF sync, arbiter, ack sync)
misses the core's fixed ~58 ns read latency. Sequential prefetch can hide hits but not branches/jumps.
Remaining options: frame-aligned freezes only; slower SNES clock; keep ROM in a small SDRAM/BRAM cache
filled from DDR3 (needs a much faster request path in the fast clock domain).
