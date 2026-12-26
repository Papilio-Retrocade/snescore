// `define LATTICE
`define GOWIN
`define NANO         // Nano 20K clock tree (GW2A-18 rPLLs): same die family as the Retrocade
`define RETROCADE
`define CORE_ID_VAL 0   // no built-in Companion menu: the core serves its own XML (like NanoApple2)

`define DDR3_HYB      // ROM, WRAM, BSRAM on the Tang Primer module DDR3; ARAM and VRAM stay on the carrier SDRAM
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
`define RETROCADE_DEBUG


`define WRAM_SD
`define NO_STALL
// Test modes of sdram_snes_ddr3.v, they replace the game. ROM_SUM keeps the game and adds a loader checksum and a count of
// late ROM reads to the overlay.
// `define DDR3_DIAG
// `define DDR3_STRESS   // reset stress test instead of the game: see sdram_snes_ddr3.v
// `define ROM_SUM
