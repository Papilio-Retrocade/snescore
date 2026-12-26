// `define LATTICE
`define GOWIN
`define NANO         // Nano 20K clock tree (GW2A-18 rPLLs): same die family as the Retrocade
`define RETROCADE
`define CORE_ID_VAL 0   // no built-in Companion menu: the core serves its own XML (like NanoApple2)

`define DDR3_HYB      // module DDR3 pins, loader FIFO, debug rows
`define DDR3_ONLY     // every memory in the module DDR3; the carrier SDRAM is not used
`define SDRAM_3CH
// `define BSRAM_BRAM
`define CHIP_DSPn
// `define CHIP_GSU

// enable the individual controller interfaces
// `define CONTROLLER_SNES
// `define CONTROLLER_DS2
// `define CONTROLLER_USB_HID  // requires a board-specific 60 MHz uclk connection

// enable the mistle framework (incl. its controller ports)
`define MISTLE

// Papilio Retrocade: ESP32 FPGA-Companion on the PMOD only, no internal BL616
// `define MCU_ALT

`define SDRAM_DATA_WIDTH 16
`define SDRAM_ROW_WIDTH 13
// SDRAM_16M is for 16 MiB chips. The Retrocade W9825G6KH is 32 MiB (13 row bits): ROM and WRAM in bank 0.
// `define SDRAM_16M

`define SNES_FREQ 21_484_400
`define PIXEL_FREQ 74_250_000

`define S0_N   // Retrocade Key1 (T10) is active low
`define S1_N   // no second button: the unconnected pin idles high (pull-up) = released
`define LED_N
// `define RETROCADE_DEBUG   // counters over the picture (STATUS.md); the DDR3_ diagnostics below need it too


// `define DDR3_STRESS   // reset stress test instead of the game: see sdram_snes_ddr3only.v
// `define DDR3_SHADOW   // game with a check of WRAM and ARAM reads against copies in block RAM: see snestang_top.v
// `define DDR3_TRACE    // game with the commands before the first late access on the overlay: see sdram_snes_ddr3only.v
// `define DDR3_ROMCHK   // the cartridge is read back twice before the game starts, sums in rows 2 to 4: see snestang_top.v
// `define DDR3_PARITY   // every byte of ARAM and VRAM against a parity copy; needs CHIP_DSPn off: see snestang_top.v
// `define DDR3_CRASH    // every byte of WRAM, and the CPU jumps before a game restart; needs CHIP_DSPn off: see snestang_top.v
// `define DDR3_APU      // sound CPU handshake on the overlay: see snestang_top.v
// `define DDR3_DUMP     // CPU jump history and pages of ROM and audio RAM on the overlay: see snestang_top.v
// `define DDR3_BUS      // CPU bus trace around a crash on the overlay: see snestang_top.v
// `define DDR3_ROMPAR   // ROM reads of the running game against the parity of the loaded words, on the overlay: see snestang_top.v
// `define DDR3_WAITS    // wait states by cause on the overlay: see snestang_top.v
