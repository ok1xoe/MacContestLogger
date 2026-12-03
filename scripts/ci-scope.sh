#!/usr/bin/env bash
# Decides how much of the test suite a pull request needs.
#   scripts/ci-scope.sh <base-ref>      reads `git diff --name-only <base-ref>...HEAD`
#   scripts/ci-scope.sh --self-test
# Prints "data" when every changed file is contest data, documentation or a test that only checks that data;
# prints "full" for anything else (including an empty or unreadable diff). Full is always the safe answer.
set -euo pipefail

# Test files (by file name) that only check the published data and definitions.
DATA_TESTS='(PublishedContestData|ContestDataLayout|ContestDataCompatibility|Dxlog[A-Za-z0-9]*|UdcDefinitions|CalendarContestDefinitions)[A-Za-z0-9]*Tests\.swift'

classify() {
  local seen=0 f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    seen=1
    case "$f" in
      contest-data/*|docs/*|README.md) ;;
      Tests/*/*)
        if ! printf '%s\n' "${f##*/}" | grep -Eq "^${DATA_TESTS}$"; then echo full; return; fi ;;
      *) echo full; return ;;
    esac
  done
  if [ "$seen" = 1 ]; then echo data; else echo full; fi
}

if [ "${1:-}" = "--self-test" ]; then
  check() { # expected, files...
    local want=$1 got; shift
    got=$(printf '%s\n' "$@" | classify)
    [ "$got" = "$want" ] || { echo "ci-scope self-test: expected $want, got $got for: $*"; exit 1; }
  }
  check data contest-data/cqww.yaml docs/cs/README.md README.md
  check data Tests/MCLCoreTests/Yaml/UdcDefinitionsTests.swift Tests/MCLCoreTests/Yaml/DxlogBatchOneDefinitionsTests.swift
  check data Tests/MCLCoreTests/Lists/PublishedContestDataTests.swift
  check full Sources/MCLCore/Foo.swift docs/a.md
  check full Package.swift
  check full scripts/test.sh
  check full .github/workflows/ci.yml contest-data/a.yaml
  check full Tests/MCLCoreTests/Core/OtherTests.swift contest-data/a.yaml
  check full Tests/MCLCoreTests/Fixtures/x-java.json.gz
  check full ""
  echo "ci-scope self-test ok"
  exit 0
fi

base=${1:?usage: ci-scope.sh <base-ref> | --self-test}
git diff --name-only "$base"...HEAD 2>/dev/null | classify || echo full
