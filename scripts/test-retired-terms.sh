#!/usr/bin/env bash
# Runs check-retired-terms.sh in a copy of the tracked tree with and without
# a pending Change Intent, and checks that a missing required root still fails.

set -euo pipefail

cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

copy() {
  rm -rf "$work/tree"
  mkdir "$work/tree"
  git ls-files -z | tar --null -T - -cf - | tar -xf - -C "$work/tree"
}

copy
rm -rf "$work/tree/.intentional/intents"
bash "$work/tree/scripts/check-retired-terms.sh"

copy
mkdir -p "$work/tree/.intentional/intents"
printf -- '---\nbump: patch\n---\nA pending intent.\n' >"$work/tree/.intentional/intents/test.md"
bash "$work/tree/scripts/check-retired-terms.sh"

copy
rm -rf "$work/tree/docs"
if bash "$work/tree/scripts/check-retired-terms.sh" 2>"$work/err"; then
  echo "check-retired-terms.sh passed with the docs root missing" >&2
  exit 1
fi
grep -q 'scan root missing: docs' "$work/err"
echo "retired-term check: pass with and without pending intents, fail on a missing required root"
