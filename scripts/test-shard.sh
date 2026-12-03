#!/usr/bin/env bash
# Runs one shard of the test suite.
#   scripts/test-shard.sh <shard> <count>     run the tests of shard <shard> (0-based) out of <count>
#   scripts/test-shard.sh --self-test
#
# The shards are made from `swift test list`: a test belongs to a unit (its suite, or the test itself when it is
# not inside a suite), the unit is hashed by name into one of <count> shards. Every shard computes the partition
# from the same list, so the shards cover every test exactly once; the self-test proves that, and a shard fails
# when the number of tests that ran differs from the number the partition gave it.
set -euo pipefail

# partition <mode> <shard> <count>: reads the test list on stdin.
#   mode "filter": a regular expression (one line) that matches exactly the tests of the shard
#   mode "count":  how many tests the shard holds
partition() {
  awk -v mode="$1" -v shard="$2" -v count="$3" '
    BEGIN { for (i = 0; i < 256; i++) ord[sprintf("%c", i)] = i }
    function hash(s,   h, i) {
      h = 7
      for (i = 1; i <= length(s); i++) h = (h * 31 + ord[substr(s, i, 1)]) % 1000003
      return h
    }
    /\// || /\(/ {
      slash = index($0, "/")
      unit = slash ? substr($0, 1, slash - 1) : $0
      if (hash(unit) % count != shard) next
      n++
      if (!(unit in seen)) {
        seen[unit] = 1
        esc = unit
        gsub(/[][\\.^$*+?(){}|]/, "\\\\&", esc)
        parts[++p] = "^" esc (slash ? "/" : "")
      }
    }
    END {
      if (mode == "count") { print n + 0; exit }
      out = ""
      for (i = 1; i <= p; i++) out = out (i > 1 ? "|" : "") parts[i]
      print out
    }'
}

if [ "${1:-}" = "--self-test" ]; then
  sample='MCLCoreTests.AlphaTests/one()
MCLCoreTests.AlphaTests/two(x:)
MCLCoreTests.BetaTests/NestedSuite/deep()
MCLCoreTests.BetaTests/three()
MCLCoreTests.GammaTests/four()
MCLAppModelTests.DeltaTests/five()
MCLAppModelTests.epsilon()
RTTYModemTests.zeta()
RTTYModemTests.DecodeAccuracyTests/eta(noiseRms:maxErrors:)
MCLCoreTests.Pi.3.Tests/six()'
  total=$(printf '%s\n' "$sample" | grep -c .)
  for n in 1 2 3 5; do
    sum=0
    for ((k = 0; k < n; k++)); do
      c=$(printf '%s\n' "$sample" | partition count "$k" "$n")
      sum=$((sum + c))
      re=$(printf '%s\n' "$sample" | partition filter "$k" "$n")
      # The filter selects exactly the tests the count says.
      m=0
      if [ "$c" -gt 0 ]; then m=$(printf '%s\n' "$sample" | grep -Ec -- "$re"); fi
      [ "$m" = "$c" ] || { echo "test-shard self-test: shard $k/$n filter selects $m, count says $c"; exit 1; }
    done
    [ "$sum" = "$total" ] || { echo "test-shard self-test: $n shards hold $sum of $total tests"; exit 1; }
  done
  # A test belongs to one shard only.
  for t in $(printf '%s\n' "$sample" | tr ' ' '_'); do
    hits=0
    for ((k = 0; k < 3; k++)); do
      re=$(printf '%s\n' "$sample" | partition filter "$k" 3)
      if [ -n "$re" ] && printf '%s\n' "$t" | grep -Eq -- "$re"; then hits=$((hits + 1)); fi
    done
    [ "$hits" = 1 ] || { echo "test-shard self-test: $t is in $hits shards"; exit 1; }
  done
  echo "test-shard self-test ok"
  exit 0
fi

shard=${1:?usage: test-shard.sh <shard> <count> | --self-test}
count=${2:?usage: test-shard.sh <shard> <count> | --self-test}

dir=$(cd "$(dirname "$0")" && pwd)
list=$(mktemp)
log=$(mktemp)
trap 'rm -f "$list" "$log"' EXIT

"$dir/test.sh" list 2>/dev/null | grep -E '^[A-Za-z0-9_]+\.' > "$list"
total=$(wc -l < "$list" | tr -d ' ')
expected=$(partition count "$shard" "$count" < "$list")
filter=$(partition filter "$shard" "$count" < "$list")
echo "Shard $shard of $count: $expected of $total tests"
[ "$expected" -gt 0 ] || { echo "the shard is empty"; exit 1; }

set +e
"$dir/test.sh" --filter "$filter" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
set -e
[ "$status" = 0 ] || exit "$status"

# Every test target is a separate run with its own summary line.
ran=$(grep -aEo 'Test run with [0-9]+ tests?' "$log" | grep -Eo '[0-9]+' | awk '{ n += $1 } END { print n + 0 }')
[ "$ran" = "$expected" ] || { echo "shard $shard/$count ran $ran tests, the partition gave it $expected"; exit 1; }
