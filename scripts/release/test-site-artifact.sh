#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Build the intentional.foo artifact in a scratch repository and check its layout against the site's publish-release contract.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

repo="$work/repo"
mkdir -p "$repo/scripts/release" "$repo/docs/specifications"
cp "$root/scripts/release/build-site-artifact.py" "$repo/scripts/release/"
cp "$root/docs/specifications/"*.schema.yml "$repo/docs/specifications/"
version="$(awk '/^## / { print $2; exit }' "$root/CHANGELOG.md")"
cp "$root/CHANGELOG.md" "$repo/CHANGELOG.md"
git -C "$repo" init -q
git -C "$repo" -c user.name=test -c user.email=test@example.invalid add .
GIT_COMMITTER_DATE="2026-03-04T23:30:00-05:00" git -C "$repo" -c user.name=test -c user.email=test@example.invalid commit -q -m release
GIT_COMMITTER_DATE="2026-03-04T23:30:00-05:00" git -C "$repo" -c user.name=test -c user.email=test@example.invalid tag -a "$version" -m "$version"
git -C "$repo" -c user.name=test -c user.email=test@example.invalid tag lightweight

out="$work/artifact"
outputs="$(python3 -I "$repo/scripts/release/build-site-artifact.py" "$out" --tag "$version")"
grep -Fxq "version=$version" <<<"$outputs" || { echo "artifact version is not $version: $outputs" >&2; exit 1; }
# The tag was made at 23:30 on 4 March at UTC-5, which is 5 March in UTC.
grep -Fxq "date=2026-03-05" <<<"$outputs" || { echo "artifact date is not the tag's UTC date: $outputs" >&2; exit 1; }

test -s "$out/release-notes.md"
if grep -Eq '^(---|## )' <<<"$(head -n 1 "$out/release-notes.md")"; then
  echo "release-notes.md must start with the section body, not front matter or its heading" >&2
  exit 1
fi
cmp -s "$out/CHANGELOG.md" "$root/CHANGELOG.md" || { echo "CHANGELOG.md is not the CLI changelog" >&2; exit 1; }

unexpected="$(find "$out" -mindepth 1 -maxdepth 1 ! -name release-notes.md ! -name CHANGELOG.md ! -name schemas)"
[[ -z "$unexpected" ]] || { echo "unexpected top-level artifact entries: $unexpected" >&2; exit 1; }

[[ ! -e "$out/schemas/0.2/config" ]] || { echo "the site owns schemas/0.2/config; the artifact must not carry it" >&2; exit 1; }
test -s "$out/schemas/0.6/config"
test -s "$out/schemas/0.6/init-plan"
count=0
while IFS= read -r -d '' schema; do
  relative="${schema#"$out/schemas/"}"
  test "$(jq -r '."$id"' "$schema")" = "https://intentional.foo/schemas/$relative"
  count=$((count + 1))
done < <(find "$out/schemas" -type f -print0)
(( count >= 5 )) || { echo "expected at least five schemas, found $count" >&2; exit 1; }

occupied="$work/occupied"
mkdir -p "$occupied"
echo keep >"$occupied/unrelated.txt"
if python3 -I "$repo/scripts/release/build-site-artifact.py" "$occupied" --tag "$version" >/dev/null 2>&1; then
  echo "an output directory holding other files must be refused" >&2
  exit 1
fi
[[ "$(cat "$occupied/unrelated.txt")" == keep ]] || { echo "the refused build touched an unrelated file" >&2; exit 1; }
mkdir "$work/empty"
python3 -I "$repo/scripts/release/build-site-artifact.py" "$work/empty" --tag "$version" >/dev/null
test -s "$work/empty/release-notes.md"

if python3 -I "$repo/scripts/release/build-site-artifact.py" "$work/refused" --tag lightweight >/dev/null 2>&1; then
  echo "a lightweight tag must be refused" >&2
  exit 1
fi

echo "intentional.foo artifact for $version has its release notes, changelog and $count schemas."
