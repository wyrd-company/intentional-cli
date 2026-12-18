#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Render the formula as the release does, for each release tag form in
# fixtures/homebrew-formula-versions.txt, and run the checks the tap's
# `brew test-bot --only-tap-syntax` runs on it: style, readall and audit. Then
# load it as Homebrew does on each platform it supports and check its version.
# Needs Homebrew. The formula lives in a temporary tap, and Homebrew's cache
# and trust grant in a temporary folder; both are removed on exit.
set -euo pipefail

if ! command -v brew >/dev/null; then
  echo 'Homebrew is required: brew is not on PATH.' >&2
  exit 1
fi

temporary="$(mktemp -d)"
tap_path=""
cleanup() {
  rm -rf "$temporary"
  if [[ -n "$tap_path" ]]; then
    rm -rf "$tap_path"
    rmdir "$(dirname "$tap_path")" 2>/dev/null || true
  fi
}
trap cleanup EXIT

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export XDG_CONFIG_HOME="$temporary/config" XDG_CACHE_HOME="$temporary/cache" \
  HOMEBREW_CACHE="$temporary/cache/Homebrew" HOMEBREW_NO_AUTO_UPDATE=1
tap_user="intentional-fixture"
tap_repository="check-$(basename "$temporary" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
tap="$tap_user/$tap_repository"
taps="$(brew --repository)/Library/Taps"
tap_path="$taps/$tap_user/homebrew-$tap_repository"
mkdir -p "$XDG_CONFIG_HOME" "$temporary/archives" "$tap_path/Formula"
for target in linux-x86_64 linux-arm64 macos-arm64; do
  printf '%s' "$target" > "$temporary/archives/intentional-$target.tar.gz"
done
brew trust --tap "$tap" >/dev/null

# Prints the version Homebrew gives the formula on each platform it supports.
read -r -d '' versions <<'RUBY' || true
[[:macos, :arm], [:linux, :arm], [:linux, :intel]].each do |os, arch|
  Homebrew::SimulateSystem.with(os:, arch:) do
    puts "#{os}-#{arch} #{Formulary.factory(ARGV.fetch(0)).version}"
  end
end
RUBY

render="$(yq -er '.runs.steps[0].run' "$root/.github/actions/homebrew-formula/action.yml")"
# The fixture is read from descriptor 3, because brew may read standard input.
while read -r -u 3 release version _; do
  (
    cd "$root"
    VERSION="$version" RELEASE="$release" FILES="$temporary/archives" \
      OUTPUT="$tap_path/Formula/intentional.rb" bash -euo pipefail -c "$render"
  )
  brew style "$tap"
  brew readall --aliases --os=all --arch=all "$tap"
  brew audit --except=installed --tap="$tap"
  effective="$(brew ruby -e "$versions" "$tap/intentional")"
  expected="$(printf '%s\n' "macos-arm $version" "linux-arm $version" "linux-intel $version")"
  if [[ "$effective" != "$expected" ]]; then
    printf 'The formula for release %s gives these versions, not %s:\n%s\n' \
      "$release" "$version" "$effective" >&2
    exit 1
  fi
  echo "PASS formula for release $release passes the tap's checks and installs version $version on every platform"
done 3<"$root/scripts/release/fixtures/homebrew-formula-versions.txt"
