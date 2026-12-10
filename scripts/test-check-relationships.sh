#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Prove that check-relationships.py accepts a URL only on the relationship's own line.

set -euo pipefail

cd "$(dirname "$0")/.."
fixtures=scripts/fixtures/relationships

python3 -I scripts/check-relationships.py "$fixtures/pass" >/dev/null

expect_failure() {
  local fixture="$1" expected="$2" output
  if output="$(python3 -I scripts/check-relationships.py "$fixtures/$fixture" 2>&1)"; then
    echo "check-relationships.py accepted $fixture" >&2
    exit 1
  fi
  if ! grep -Fq "$expected" <<<"$output"; then
    echo "check-relationships.py rejected $fixture without reporting: $expected" >&2
    echo "$output" >&2
    exit 1
  fi
}

expect_failure url-in-body "AGENTS.md: references intentional-cli:"
expect_failure url-on-other-relationship "docs/technical-designs/sample.yml: related-to intentional-cli:"

echo "Relationship check fixtures behave as expected."
