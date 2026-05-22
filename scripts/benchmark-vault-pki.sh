#!/usr/bin/env bash
set -euo pipefail

REQUESTS="${1:-50}"
PARALLELISM="${2:-10}"
ROLE="${3:-internal-dot-local}"
MOUNT="pki_int/issue/$ROLE"
BENCH_DIR="/tmp/pki-benchmark-$(date +%Y%m%d-%H%M%S)"
RESULTS="$BENCH_DIR/results.txt"

mkdir -p "$BENCH_DIR"

echo "=========================================="
echo "Vault PKI Benchmark"
echo "=========================================="
echo "Total requests: $REQUESTS"
echo "Parallelism:    $PARALLELISM"
echo "Role:           $ROLE"
echo "=========================================="

START_TIME=$(date +%s%N)
COMPLETED=0
FAILED=0
rm -f "$BENCH_DIR/times.txt"
touch "$BENCH_DIR/times.txt"

# Run in batches of $PARALLELISM
BATCHES=$(( (REQUESTS + PARALLELISM - 1) / PARALLELISM ))
COUNT=0

for batch in $(seq 1 "$BATCHES"); do
  for i in $(seq 1 "$PARALLELISM"); do
    COUNT=$((COUNT + 1))
    [ "$COUNT" -gt "$REQUESTS" ] && break

    (
      T_START=$(date +%s%N)
      OUT=$("vault" write "$MOUNT" \
        common_name="benchmark-$COUNT.pki-system.svc" \
        ttl="1h" 2>&1)
      T_END=$(date +%s%N)

      DURATION_MS=$(( (T_END - T_START) / 1000000 ))
      echo "$DURATION_MS" >> "$BENCH_DIR/times.txt"

      if echo "$OUT" | grep -qi "error"; then
        echo "$OUT" > "$BENCH_DIR/error-$COUNT.log"
      fi
    ) &
  done
  wait
done

wait

END_TIME=$(date +%s%N)
TOTAL_DURATION_MS=$(( (END_TIME - START_TIME) / 1000000 ))
TOTAL_DURATION_S=$(( TOTAL_DURATION_MS / 1000 ))

# Parse latency results
TIMES=$(cat "$BENCH_DIR/times.txt")
[ -z "$TIMES" ] && TIMES="0"

SORTED=$(echo "$TIMES" | sort -n)
COUNT_RESULTS=$(echo "$TIMES" | wc -l)
TOTAL_MS=$(echo "$TIMES" | paste -sd+ - | bc 2>/dev/null || echo 0)
AVG_MS=$(( TOTAL_MS / (COUNT_RESULTS > 0 ? COUNT_RESULTS : 1) ))

# Calculate percentiles
P50=$(echo "$SORTED" | awk -v n="$COUNT_RESULTS" 'BEGIN{idx=int(n*0.5)+1} NR==idx{print}')
P90=$(echo "$SORTED" | awk -v n="$COUNT_RESULTS" 'BEGIN{idx=int(n*0.9)+1} NR==idx{print}')
P99=$(echo "$SORTED" | awk -v n="$COUNT_RESULTS" 'BEGIN{idx=int(n*0.99)+1} NR==idx{print}')

# Count errors
ERROR_COUNT=$(ls "$BENCH_DIR"/error-*.log 2>/dev/null | wc -l)
SUCCESS_COUNT=$((COUNT - ERROR_COUNT))
OPS=$(echo "scale=2; $COUNT_RESULTS / $TOTAL_DURATION_S" | bc 2>/dev/null || echo 0)

echo ""
echo "=========================================="
echo "Results"
echo "=========================================="
echo "Total requests:   $COUNT_RESULTS"
echo "Successful:       $SUCCESS_COUNT"
echo "Errors:           $ERROR_COUNT"
echo "Total duration:   ${TOTAL_DURATION_S}s"
echo "Ops/sec:          $OPS"
echo ""
echo "Latency (ms):"
echo "  Average:        ${AVG_MS}ms"
echo "  p50 (median):   ${P50:-N/A}ms"
echo "  p90:            ${P90:-N/A}ms"
echo "  p99:            ${P99:-N/A}ms"
echo "=========================================="
echo "Full results saved to: $BENCH_DIR/"

# Optionally show resource usage tip
echo ""
echo "Tip: monitor Vault pods during benchmark:"
echo "  kubectl top pods -n vault"
