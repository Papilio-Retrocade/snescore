# Builds the bench (f.vvp) with Icarus Verilog, which has to be on the PATH. Then: vvp f.vvp [+OWE] (about 8 minutes), or phi.sh.
# GOWIN_PRIM: Gowin's own model of its primitives, from the IDE installation; it may not be copied into this repository.
GOWIN_PRIM=${GOWIN_PRIM:-/c/Gowin/Gowin_V1.9.11.03_Education_x64/IDE/simlib/gw2a/prim_sim.v}
cd "$(dirname "$0")"; F=${1:-../../src/retrocade_ddr3only/sdram_snes_ddr3only.v}
(echo '`timescale 1ps/1ps'; cat $F) > w.x.v; rm -f f.vvp
iverilog -o f.vvp -DPR -DTPPU=${TPPU:-28000} -D SIM -D TDLY=0 -D ATT=1 -DT0=1 -g2012 -I . tb.v w.x.v stub.v "$GOWIN_PRIM" 2>&1 | grep -vE "warning|timescale" | head
