#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Run check-wyrd-foo-manifest.sh against each fixture in scripts/fixtures/wyrd-foo/.
#
# Each fixture is laid over a scratch copy of the files wyrd.foo's validator
# reads (docs/user/, .intentional/, CHANGELOG.md, LICENSE) and the
# announcement workflow, then staged in a scratch Git index, which the folder
# rule reads. A fixture's docs/user that is a symbolic link replaces the
# folder. An empty
# expected.txt means the check passes; otherwise the check fails and its
# output holds expected.txt's line.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixtures="$root/scripts/fixtures/wyrd-foo"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
for fixture in "$fixtures"/*/; do
  name="$(basename "$fixture")"
  repo="$work/$name"
  mkdir -p "$repo/docs"
  cp -R "$root/docs/user" "$repo/docs/user"
  cp -R "$root/.intentional" "$root/CHANGELOG.md" "$root/LICENSE" "$repo/"
  mkdir -p "$repo/.github/workflows"
  cp "$root/.github/workflows/publish-wyrd-foo.yml" "$repo/.github/workflows/"
  if [[ -L "$fixture/docs/user" ]]; then
    rm -rf "$repo/docs/user"
  fi
  # Lay the fixture over the copy; cp -a keeps symbolic links as links.
  cp -a "$fixture/." "$repo/"
  rm "$repo/expected.txt"
  git -C "$repo" init -q
  git -C "$repo" add -A
  expected="$(cat "$fixture/expected.txt")"
  if output="$(bash "$root/scripts/check-wyrd-foo-manifest.sh" "$repo" 2>&1)"; then
    status=pass
  else
    status=fail
  fi
  if [[ -z "$expected" && "$status" != pass ]]; then
    echo "$name: expected the check to pass; it failed:" >&2
    echo "$output" >&2
    failures=$((failures + 1))
  elif [[ -n "$expected" && ( "$status" != fail || "$output" != *"$expected"* ) ]]; then
    echo "$name: expected the check to fail with: $expected; it ${status}ed:" >&2
    echo "$output" >&2
    failures=$((failures + 1))
  fi
done

if (( failures > 0 )); then
  exit 1
fi
echo "wyrd.foo manifest fixtures behave as expected."
