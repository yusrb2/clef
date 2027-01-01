#!/usr/bin/env bash
set -euo pipefail

# Generates a 50,000-line .chs file and checks clef binary startup/non-TTY exit latency.
TMP_FILE="/tmp/clef_stress_50k.chs"
trap 'rm -f "$TMP_FILE"' EXIT

python3 -c '
with open("'"$TMP_FILE"'", "w") as f:
    for i in range(50000):
        f.write(f"imm line_{i}: NUMBER = {i}\n")
'

LINE_COUNT=$(wc -l < "$TMP_FILE")
START_NS=$(date +%s%N)
./clef "$TMP_FILE" < /dev/null >/dev/null 2>&1 || true
END_NS=$(date +%s%N)
ELAPSED_MS=$(( (END_NS - START_NS) / 1000000 ))
echo "Stress file: ${LINE_COUNT} lines | startup + non-TTY guard exit: ${ELAPSED_MS} ms"
ls -lh ./clef
