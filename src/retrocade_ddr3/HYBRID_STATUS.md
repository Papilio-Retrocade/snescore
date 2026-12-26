# SNES on Retrocade DDR3: hybrid status (Dec 25 2026, late)

**Works on the board (SRAM loads only).** Branch `feature/ddr3-hybrid`. ROM and BSRAM are on the Tang Primer 20K module
DDR3, WRAM, ARAM and VRAM on the carrier SDRAM. The core is never frozen.
Build: `gw_sh build.tcl retrocade_ddr3`.

| Test | Result |
|---|---|
| DDR3 reset stress test, 8 variants, 3 builds | 0 of 5592 resets failed |
| HelloWorld.sfc, Rings.sfc | picture right |
| 4 MB FastROM game, 2 minutes with counters | 0 late ROM reads, longest wait 12 pclk (120 ns), loaded image matches the file |
| Same game, stills every 2 s for 140 s, beside a fresh stock build | same scenes at the same times |

Not tested yet: BSRAM saves on DDR3, sound by ear, gamepad play, long runs, a warm board, other boards, DSP-1 games.

## What was wrong
1. **CK left the chip over general routing**, with a delay that changed in every build. It now comes from an OSER8 next to
   the commands.
2. **SERDES blocks left reset on different fclk edges.** Every block has its own divide-by-4 counter. fclk is now stopped
   while the reset is released, and the DQS clocks are held while a delay setting changes. Same bitstream: 0 of 500
   resets fail with both, 250 of 250 in every variant without one of them.
3. **Write data went out one CK late**, so words landed two columns further on. It looked like a read problem. The fix was
   first to send the data one CK earlier; now WRITE itself goes out one CK later.
4. **READ went out one CK too early** for the capture.
5. **Address pins sit on two HCLK trees** and an address was valid for one CK only. One CK of skew broke every command, and
   placement decided whether that happened. The address now stays for the whole pclk with the command in the middle.
6. **Refresh collided with ROM reads.** It now runs right after a ROM read or in a CPU cycle that needs no ROM word.
7. **The SNES left reset before the loader FIFO was empty.** It now waits for `loaded`.

6 and 7 went in together, so which one fixed the picture is not known.

## ROM timing
The CPU puts the address out at the start of its cycle and samples at the end: 6 mclk (279 ns) for FastROM, 8 mclk
(372 ns) otherwise. Data arrives about 190 ns after the address. The 58 ns limit in earlier versions of this file was
wrong: that is how fast the SDRAM answers, not what the CPU needs.

## Test modes (config.vh)
- `DDR3_STRESS`: 250 resets for each of 8 variants, results on the overlay.
- `DDR3_DIAG`: which burst slots read right at each gate position.
- `ROM_SUM`: checksum of the loaded image, count of late ROM reads. Runs with the game.

## Known weak spots
- Setup on the last register before a clock gate (`stop_m?` to `stop_?`) misses by up to 0.6 ns in some builds. The address
  timing above tolerates one CK of difference between the gates, and builds with that miss passed the stress test.
- The build does not fail on negative slack yet. Check the timing report by hand.
- `dqs_hold` to HOLD shows a hold violation of -9.3 ns because of its multicycle constraint; it is not a real path.

## Earlier conclusions that were wrong
- "Runtime eye training fixes the DDR3 reads" (build 17): that build had a lucky placement.
- "The read window is wide, all 32 settings pass": the gate position had no effect on the slot that was read.
- "Without freezing the core the DDR3 is too slow": see ROM timing.
- Freezing the core with `snes_enable` does break the picture (STALL_TEST on the stock design), but is not needed.

Recovery when the board drops off Wi-Fi: pulse DTR/RTS on the ESP USB serial port, then load within about 10 s.
