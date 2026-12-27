#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
tap="$temporary/tap"
remote="$temporary/remote.git"
mkdir -p "$temporary/homebrew-formula" "$temporary/archives"

git init -q --bare -b main "$remote"
git init -q -b main "$tap"
git -C "$tap" -c user.name=Fixture -c user.email=fixture@example.invalid \
  commit -q --allow-empty -m 'Initialize test tap'
git -C "$tap" remote add origin "$remote"
git -C "$tap" push -q origin main

# Run the publisher's shell against the local tap and staged file. No GitHub
# credential or remote repository is used.
publish="$(yq -er '.jobs.publish.steps[] |
  select(.name == "Commit and push the staged formula") | .run' "$root/.github/workflows/publish-homebrew.yml")"
expected_path=Formula/intentional.rb
staged="$temporary/homebrew-formula/intentional.rb"
version=1.2.10
for target in linux-x86_64 linux-arm64 macos-arm64; do
  printf '%s' "$target" > "$temporary/archives/intentional-$target.tar.gz"
done
render="$(yq -er '.runs.steps[0].run' "$root/.github/actions/homebrew-formula/action.yml")"
render_formula() {
  (
    cd "$root"
    VERSION="$3" RELEASE="$1" FILES="$temporary/archives" OUTPUT="$2" \
      bash -euo pipefail -c "$render"
  )
}

# Each case is a release tag, the version and whether the formula names the
# version. Homebrew 7.0.21's Version.parse reads the version from the macOS
# arm64, Linux arm64 and Linux x86_64 URLs only in the cases marked no; from
# the others it reads 64, 64 and 86.64, and `brew audit` rejects a version
# line that repeats what it reads. scripts/release/audit-homebrew-formula.sh
# checks the same cases with Homebrew itself.
while read -r release release_version named; do
  render_formula "$release" "$staged" "$release_version"
  if [[ "$named" == yes ]]; then
    if ! grep -Fxq "  version \"$release_version\"" "$staged"; then
      echo "The formula for release $release does not name version $release_version." >&2
      exit 1
    fi
  elif grep -Eq '^ *version ' "$staged"; then
    echo "The formula for release $release repeats the version the URL gives." >&2
    exit 1
  fi
  for target in linux-x86_64 linux-arm64 macos-arm64; do
    grep -Fq "https://github.com/wyrd-company/intentional-cli/releases/download/$release/intentional-$target.tar.gz" "$staged"
  done
done <"$root/scripts/release/fixtures/homebrew-formula-versions.txt"
render_formula "$version" "$staged" "$version"
render_formula "$version" "$temporary/repeated.rb" "$version"
cmp "$staged" "$temporary/repeated.rb"
echo 'PASS formula uses the release tag in all archive URLs and names the version only when Homebrew cannot read it from the URLs'

run_publish() {
  (
    cd "$tap"
    GITHUB_REPOSITORY=wyrd-company/intentional-cli GITHUB_WORKSPACE="$root" \
      RELEASE="$version" VERSION="$version" RUNNER_TEMP="$temporary" \
      FORMULA="$1" bash -euo pipefail -c "$publish"
  )
}

run_publish "$expected_path"
cmp "$staged" <(git --git-dir="$remote" show "main:$expected_path")
published="$(git --git-dir="$remote" rev-parse main)"
echo 'PASS staged bytes reach the tap'

run_publish "$expected_path"
test "$(git --git-dir="$remote" rev-parse main)" = "$published"
echo 'PASS identical formula leaves the tap unchanged'

ln -s "$expected_path" "$tap/intentional.rb"
if run_publish intentional.rb >"$temporary/unsafe-output" 2>&1; then
  echo 'The publisher accepted a symlink destination.' >&2
  exit 1
fi
grep -F 'must be relative and contain no symbolic links' "$temporary/unsafe-output"
test "$(git --git-dir="$remote" rev-parse main)" = "$published"
echo 'PASS symlink destination is refused without writing the tap'
