# SNES with all memory in the module DDR3: status

Paused on 26 December 2026 at a working state. Goal: run every Retrocade core without the SDRAM chip on the carrier board.
Until then the SDRAM (or at least its footprint) stays on the board.

## What works
- Cartridge ROM, WRAM, save RAM, audio RAM and VRAM all sit in DDR3. The carrier SDRAM is not used.
- Tested on one board, loaded to SRAM: Zelda 6 of 6 starts and Super Mario World 2 of 2, about 25 s each, checked by pictures and
  counters: 0 forced refreshes, 0 lost writes, 0 late VRAM or audio RAM accesses.

## Not tested with this version
- Long runs, other games (FF5, Super Mario Kart with its DSP, Donkey Kong and the test ROMs ran on earlier versions), writing and reloading
  saves, play with a gamepad, a warm board, a second board.
- The hybrid (`retrocade_ddr3`) and stock builds after the last changes to the shared files (`CPU.v`, `CPU_components.vhd`, `SNES.vhd`, `main.v`,
  `snestang_top.v`). There the new input is tied to 0, but `$420x/$43xx` writes now also need ENABLE.

## Open: timing
pclk setup (86.4 MHz) still misses by 0.3 ns in the build tested and by up to 1.2 ns in two other placements. The paths go from the scheduler
(`o_*`, `p_*`) to the DDR3 address and data registers (`u_ddr3/A_*`, `wd1_*`). A small edit can move this either way: compare several
placements (`place_option`, `route_option` in `build.tcl`) and look at the report before loading.
"pclk Hold -21.6 ns, 2 endpoints" is in every build and does no harm.

## Rules that were expensive to find
- **Never pause the console at an arbitrary moment.** The CPU and DMA write strobes start in the middle of a bus cycle, and only while ENABLE
  is high, so a pause there loses the write. The games hang seconds later. The safe pause is ENABLE low for exactly the clock that ends a
  bus cycle; then the cycle repeats (`ddr_wait`, `CYCLE_WAIT`). The frame sync pause is safe because it starts in the CPU's own refresh.
- **Picture and audio RAM reads cannot wait, the CPU can.** VRAM has 11 pclk, audio RAM 16, ROM 17 (then a wait state), WRAM about 25.
- **A busy picture leaves one pclk per dot for a refresh**, and with steady 8 mclk bus cycles the CPU keeps step with the dots. In one of the four
  alignments that pclk was never allowed, so refreshes piled up and were forced into the picture and the sound. It depended on how the game
  happened to start. From two owed refreshes on the CPU's window is ignored.
- Catching up by repeated bus cycles is for blanking only. In the picture every wait closes the refresh windows, and it never ends.

## Overlay (8 rows of 16 bits, green = 1)
1. init done, wr_early, stop_ph, attempts, forced refreshes / 2. lost VRAM writes / 3. latency, slots, eye width / 4. wait states /
5. late VRAM reads, longest / 6. late ROM reads, longest (covered by wait states) / 7. late WRAM accesses, longest / 8. late audio RAM accesses, longest.
Good: the right half of row 1, row 2 and the left halves of rows 5 and 8 are all blue.
`DDR3_TRACE` in `config.vh` shows the commands before the first late access instead.

## Simulation
`sim/ddr3only/run.sh`, then `vvp f.vvp +OWE` (long run, about 8 minutes), or `phi.sh` (busy picture in all four alignments). Data errors
print "got ... want"; late ROM reads are expected.

## Next
1. A soak of an hour and more games on this version, then the timing margin.
2. Mega Drive (MegaDriveNano `feature/ddr3-fit`). It has one memory port with a handshake that accepts any latency, so a smaller single port
   version of this controller (PHY, training and refresh as they are) should do. Nothing of this is built yet.
