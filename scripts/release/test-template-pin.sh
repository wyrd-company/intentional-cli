#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
template="$temporary/template.yml"
expected="$temporary/expected.yml"
updater="$root/scripts/release/update-template-pin.py"
commit=0123456789abcdef0123456789abcdef01234567
version=0.6.2-rc.1

printf 'published arm64 archive' >"$temporary/intentional-linux-arm64.tar.gz"
printf 'published x86_64 archive' >"$temporary/intentional-linux-x86_64.tar.gz"
printf 'unused checksum manifest' >"$temporary/SHA256SUMS"
x64="$(sha256sum <"$temporary/intentional-linux-x86_64.tar.gz")"
arm64="$(sha256sum <"$temporary/intentional-linux-arm64.tar.gz")"

for bootstrap in '    bootstrap_repository: wyrd-company/intentional' '    # Bootstrap is complete.'; do
  cat >"$template" <<TEMPLATE
name: release-chain

data:
  intentional:
    repository: wyrd-company/intentional-cli
    version: "0.5.1" # installed version
    action_sha: old-commit
$bootstrap
    sha256:
      linux-x86_64: old-x64
      linux-arm64: old-arm64

  another_component:
    version: "0.5.1"
TEMPLATE
  sed -e "s|version: \"0.5.1\" #|version: \"$version\" #|" \
    -e "s|old-commit|\"$commit\"|" \
    -e "s|old-x64|\"${x64%% *}\"|" \
    -e "s|old-arm64|\"${arm64%% *}\"|" "$template" >"$expected"

  python3 "$updater" "$template" "$version" "$commit" "$temporary"
  cmp "$expected" "$template"
  python3 "$updater" "$template" "$version" "$commit" "$temporary"
  cmp "$expected" "$template"
done

rm "$temporary/intentional-linux-arm64.tar.gz"
if python3 "$updater" "$template" "0.6.3" "$commit" "$temporary" 2>"$temporary/error"; then
  echo "The pin update succeeded with a missing arm64 archive." >&2
  exit 1
fi
grep -Fq intentional-linux-arm64.tar.gz "$temporary/error"
cmp "$expected" "$template"
echo "Template pin checks passed with and without bootstrap, on retry, and with a missing archive."
