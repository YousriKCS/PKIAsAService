#!/usr/bin/env bash
set -euo pipefail

# ──────────────────────────────────────────────
# Vault PKI Benchmark — universal bash edition
# ──────────────────────────────────────────────
# Usage:
#   ./benchmark-vault-pki.sh [options]
#
# Options:
#   -n, --requests N        Total certificate requests (default: 50)
#   -p, --parallelism N     Concurrent requests per batch (default: 10)
#   -r, --role NAME         Vault PKI role (default: internal-dot-local)
#   -t, --ttl DURATION      Certificate TTL (default: 1h)
#   -m, --mount PATH        PKI mount path (default: pki_int)
#       --scalability       Run multiple parallelism levels (1,2,5,10,20,50)
#       --no-resource-mon   Disable kubectl top sampling
#   -h, --help              Show this help
#
# Requires: vault, kubectl (optional for resource monitoring)

# ── Config ────────────────────────────────────
REQUESTS=50
PARALLELISM=10
ROLE="internal-dot-local"
TTL="1h"
MOUNT="pki_int"
SCALABILITY=false
MONITOR_RESOURCES=true

# ── Parse args ────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--requests)       REQUESTS="$2";       shift 2 ;;
    -p|--parallelism)    PARALLELISM="$2";     shift 2 ;;
    -r|--role)           ROLE="$2";           shift 2 ;;
    -t|--ttl)            TTL="$2";            shift 2 ;;
    -m|--mount)          MOUNT="$2";          shift 2 ;;
    --scalability)       SCALABILITY=true;    shift   ;;
    --no-resource-mon)   MONITOR_RESOURCES=false; shift ;;
    -h|--help)           grep '^#' "$0" | sed -n '4,20p' | sed 's/^# \?//'; exit 0 ;;
    *)                   echo "Unknown option: $1"; exit 1 ;;
  esac
done

MOUNT_PATH="$MOUNT/issue/$ROLE"
BENCH_DIR="/tmp/pki-benchmark-$(date +%Y%m%d-%H%M%S)"

# ── Prerequisites ─────────────────────────────
command -v vault >/dev/null 2>&1 || { echo "FATAL: vault CLI not found"; exit 1; }

if ! vault token lookup --format=json >/dev/null 2>&1; then
  echo "FATAL: vault not authenticated or unreachable. Run 'vault login' first."
  exit 1
fi

if ! vault read "$MOUNT/roles/$ROLE" >/dev/null 2>&1; then
  echo "FATAL: role '$ROLE' not found at $MOUNT/roles/$ROLE"
  exit 1
fi

if $MONITOR_RESOURCES; then
  if ! command -v kubectl >/dev/null 2>&1; then
    echo "WARN: kubectl not found — resource monitoring disabled"
    MONITOR_RESOURCES=false
  fi
fi

mkdir -p "$BENCH_DIR"

# ── Resource monitor ─────────────────────────
RESOURCE_MON_PID=""
if $MONITOR_RESOURCES; then
  RESOURCE_CSV="$BENCH_DIR/resources.csv"
  echo "timestamp,namespace,pod,cpu_cores,memory_bytes" > "$RESOURCE_CSV"

  {
    while true; do
      ts=$(date +%H:%M:%S)
      kubectl top pods -n vault --no-headers 2>/dev/null | while read -r pod cpu mem rest; do
        cpu_c=$(echo "$cpu" | sed 's/m//')
        echo "$ts,vault,$pod,$cpu_c,$mem" >> "$RESOURCE_CSV"
      done
      sleep 2
    done
  } &
  RESOURCE_MON_PID=$!
fi

# ── Cleanup handler ──────────────────────────
cleanup() {
  if [ -n "$RESOURCE_MON_PID" ]; then
    kill "$RESOURCE_MON_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# ── Statistics function ───────────────────────
calc_stats() {
  local file="$1"
  local n
  n=$(wc -l < "$file")
  if [ "$n" -eq 0 ]; then
    echo "avg=0 p50=0 p90=0 p99=0"
    return
  fi

  # Sum & sort in one awk pass, then compute percentiles from sorted data
  local sum
  sum=$(awk '{s+=$1} END {print s}' "$file")
  local avg=$(( sum / n ))

  local sorted
  sorted=$(sort -n "$file")

  local p50 p90 p99
  p50=$(echo "$sorted" | awk -v n="$n" 'NR==int(n*0.5)+1{print; exit}')
  p90=$(echo "$sorted" | awk -v n="$n" 'NR==int(n*0.9)+1{print; exit}')
  p99=$(echo "$sorted" | awk -v n="$n" 'NR==int(n*0.99)+1{print; exit}')

  p50=${p50:-0}
  p90=${p90:-0}
  p99=${p99:-0}

  echo "avg=$avg p50=$p50 p90=$p90 p99=$p99"
}

# ── Single benchmark run ──────────────────────
run_benchmark() {
  local total="$1"
  local concurrent="$2"
  local label="$3"
  local dir="$BENCH_DIR/$label"
  mkdir -p "$dir"

  local times_file="$dir/times.txt"
  : > "$times_file"

  local start_time end_time
  start_time=$(date +%s%N)

  local batches count
  batches=$(( (total + concurrent - 1) / concurrent ))
  count=0

  for batch in $(seq 1 "$batches"); do
    for _ in $(seq 1 "$concurrent"); do
      count=$((count + 1))
      [ "$count" -gt "$total" ] && break

      (
        t_start=$(date +%s%N)

        if out=$(vault write "$MOUNT_PATH" \
          common_name="benchmark-${label}-${count}.pki-system.svc" \
          ttl="$TTL" 2>&1); then
          t_end=$(date +%s%N)
          duration=$(( (t_end - t_start) / 1000000 ))
          echo "$duration" > "$dir/t-$count.txt"
          echo "$out" > "$dir/request-$count.out"
        else
          t_end=$(date +%s%N)
          duration=$(( (t_end - t_start) / 1000000 ))
          echo "$duration" > "$dir/t-$count.txt"
          echo "$out" > "$dir/error-$count.log"
        fi
      ) &
    done
    wait
  done

  end_time=$(date +%s%N)
  local total_ms=$(( (end_time - start_time) / 1000000 ))

  # Merge in order
  for f in "$dir"/t-*.txt; do cat "$f"; done > "$times_file"
  rm -f "$dir"/t-*.txt

  local count_results error_count success_count
  count_results=$(wc -l < "$times_file")
  error_count=$(find "$dir" -name 'error-*.log' 2>/dev/null | wc -l)
  success_count=$((count_results - error_count))

  # Stats
  local stats
  stats=$(calc_stats "$times_file")
  eval "$stats"

  local ops
  if [ "$total_ms" -gt 0 ] && [ "$count_results" -gt 0 ]; then
    ops=$(awk "BEGIN { printf \"%.2f\", $count_results * 1000 / $total_ms }")
  else
    ops="N/A"
  fi

  printf "%-20s %-8d %-8d %-8d %-8d %-8d %-12d %-10d %-10d %-10d %-10d %-10s\n" \
    "$label" "$concurrent" "$total" "$count_results" "$success_count" \
    "$error_count" "$total_ms" "$avg" "$p50" "$p90" "$p99" "$ops"
}

# ── Main ──────────────────────────────────────
echo "=============================================="
echo " Vault PKI Benchmark"
echo "=============================================="
echo " Mount:      $MOUNT_PATH"
echo " TTL:        $TTL"
echo " Output:     $BENCH_DIR"
echo " Resource:   $([ -n "$RESOURCE_MON_PID" ] && echo "enabled" || echo "disabled")"
echo "=============================================="
echo ""

printf "%-20s %-8s %-8s %-8s %-8s %-8s %-12s %-10s %-10s %-10s %-10s %-10s\n" \
  "Run" "Parallel" "Requests" "Done" "OK" "Err" "Duration(ms)" "Avg(ms)" "p50" "p90" "p99" "Ops/s"
printf -- "----------------------------------------------------------------------------------------------------------------------\n"

if $SCALABILITY; then
  for par in 1 2 5 10 20 50; do
    run_benchmark "$REQUESTS" "$par" "par-$par"
  done
else
  run_benchmark "$REQUESTS" "$PARALLELISM" "default"
fi

printf -- "----------------------------------------------------------------------------------------------------------------------\n"
echo ""
echo "Output saved to: $BENCH_DIR/"
echo ""

if $MONITOR_RESOURCES; then
  echo "Resource usage: $BENCH_DIR/resources.csv"
  echo ""
  echo "Peak CPU per pod:"
  echo "  awk -F',' 'NR>1{print \$3,\$4}' $BENCH_DIR/resources.csv | sort -k2 -rn | head -5"
  echo ""
  echo "Avg CPU per pod:"
  echo "  awk -F',' 'NR>1{c[\$3]++;s[\$3]+\=\$4}END{for(p in c)printf \"%s %d\\n\",p,int(s[p]/c[p])}' $BENCH_DIR/resources.csv"
  echo ""
fi

echo "Baseline (run before benchmark for comparison):"
echo '  kubectl top pods -n vault'
echo ""
