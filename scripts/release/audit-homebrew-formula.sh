#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Render the formula as the release does and run the checks the tap's
# `brew test-bot --only-tap-syntax` runs on it: style, readall and audit.
# Needs Homebrew. The formula lives in a temporary tap that is removed on exit.
set -euo pipefail

if ! command -v brew >/dev/null; then
  echo 'Homebrew is required: brew is not on PATH.' >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
tap_user="intentional-fixture"
tap_repository="check-$(basename "$temporary" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9')"
tap="$tap_user/$tap_repository"
tap_path="$(brew --repository)/Library/Taps/$tap_user/homebrew-$tap_repository"
cleanup() {
  rm -rf "$temporary" "$tap_path"
  rmdir "$(dirname "$tap_path")" 2>/dev/null || true
}
trap cleanup EXIT

# Keep the trust grant in the temporary folder and leave Homebrew as it is.
export XDG_CONFIG_HOME="$temporary/config" HOMEBREW_NO_AUTO_UPDATE=1
mkdir -p "$XDG_CONFIG_HOME" "$temporary/archives" "$tap_path/Formula"
for target in linux-x86_64 linux-arm64 macos-arm64; do
  printf '%s' "$target" > "$temporary/archives/intentional-$target.tar.gz"
done
brew trust --tap "$tap" >/dev/null

render="$(yq -er '.runs.steps[0].run' "$root/.github/actions/homebrew-formula/action.yml")"
version=1.2.10
for release in "$version" "intentional@$version"; do
  (
    cd "$root"
    VERSION="$version" RELEASE="$release" FILES="$temporary/archives" \
      OUTPUT="$tap_path/Formula/intentional.rb" bash -euo pipefail -c "$render"
  )
  brew style "$tap"
  brew readall --aliases --os=all --arch=all "$tap"
  brew audit --except=installed --tap="$tap"
  echo "PASS formula for release $release passes the tap's style, readall and audit checks"
done
