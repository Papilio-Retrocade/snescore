# SNES on module DDR3: fit results (Dec 25 2026, Gowin 1.9.11.03 Education, GW2A-LV18PG256C8/I7)

| | SDRAM (retrocade, 455bb69) | DDR3 fit build |
|---|---|---|
| Logic | 17080 / 20736 (83%) | 18866 / 20736 (91%) |
| Registers | 6552 / 16173 (41%) | 8182 / 16173 (51%) |
| BSRAM | 38 / 46 | 38 / 46 |
| DSP | 16 / 24 | 16 / 24 |
| PLLs | 2 / 4 | 3 / 4 |
| Fmax mclk (21.6) | 26.4 | 25.1 |
| Fmax fclk (86.4) | 106.0 | unused (SDRAM gone) |
| Fmax hclk (74.25) | 92.7 | 83.9 |
| Fmax ddr_pclk (100 target) | - | 103.8 |
| Timing | met | met (setup and hold, all clocks) |
| Unplaced pins | none (56 ports) | none (61 ports) |

Placeholder: 1500 stages, one syn_keep register and one 4-input LUT each, about 1,500 logic elements and 1,500 registers.
Part of the change in logic is the removed sdram_snes (3-channel scheduler) against the added controller (about 1,400),
wrapper and placeholder. No fallback (DSP1 off, MSU-1 off, smaller Companion) was needed.

The wrapper is not functional yet: one 16-bit access at a time, no byte mask on the controller (DM tied low),
round-robin priority, no SNES frame schedule.
