#!/bin/bash
# The whole model for one passage, layer after layer, each layer whole and with no limit on fast memory: what program.py's one program is checked against.
# The two branches run side by side. PASSAGE and RUN as in net.py. About four minutes.
set -e; cd "$(dirname "$0")"; P=${PYTHON:-python3}; T=$(mktemp -d)
both(){ $P $1 > $T/a 2>&1 & p=$!; $P $2; wait $p || { cat $T/a; exit 1; }; cat $T/a; }
branches(){ (for k in 0 1 2 3; do $P $1_time:$k; done) > $T/t 2>&1 & p=$!; for k in 0 1 2 3; do $P $1_freq:$k; done; wait $p || { cat $T/t; exit 1; }; cat $T/t; }
$P layers.py front; branches "layers.py enc"
$P transformer.py start; for k in 0 1 2 3 4; do both "transformer.py layer:$k:t" "transformer.py layer:$k:f"; done; $P transformer.py back
branches "decoder.py dec"; $P decoder.py sound
