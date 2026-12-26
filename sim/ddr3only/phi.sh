# phi.sh [plusargs]: busy picture, steady 8 and mixed bus cycles, all four alignments between CPU and dots
cd "$(dirname "$0")"; bash run.sh; ls f.vvp >/dev/null || exit
for l in 8 0; do for p in 0 1 2 3; do vvp f.vvp +QUICK +FP=60000 +BUSY +LEN=$l +PHI=$p $@ > phi_$l$p.txt 2>&1 & done; done; wait
for l in 8 0; do for p in 0 1 2 3; do echo "len $l phase $p"; grep "mode 1" phi_$l$p.txt | cut -d'|' -f2-; tail -2 phi_$l$p.txt | head -1; done; done
