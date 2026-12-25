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
