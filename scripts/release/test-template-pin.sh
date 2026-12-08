#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
template="$temporary/template.yml"
expected="$temporary/expected.yml"
updater="$root/scripts/release/update-template-pin.py"
commit=0123456789abcdef0123456789abcdef01234567
version=0.6.2

printf 'published arm64 archive' >"$temporary/intentional-linux-arm64.tar.gz"
printf 'published x86_64 archive' >"$temporary/intentional-linux-x86_64.tar.gz"
printf 'unused checksum manifest' >"$temporary/SHA256SUMS"
x64="$(sha256sum <"$temporary/intentional-linux-x86_64.tar.gz")"
arm64="$(sha256sum <"$temporary/intentional-linux-arm64.tar.gz")"

for bootstrap in true false; do
  if [[ "$bootstrap" == true ]]; then
    bootstrap_line='    bootstrap_repository: wyrd-company/intentional'
  else
    bootstrap_line='    # Bootstrap is complete.'
  fi
  cat >"$template" <<TEMPLATE
name: release-chain

data:
  intentional:
    repository: wyrd-company/intentional-cli
    version: "0.5.1" # installed version
    action_sha: old-commit
$bootstrap_line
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

  test "$(python3 "$updater" "$template" "$version" "$commit" "$temporary")" = "$bootstrap"
  cmp "$expected" "$template"
  test "$(python3 "$updater" "$template" "$version" "$commit" "$temporary")" = "$bootstrap"
  cmp "$expected" "$template"
done

mv "$temporary/intentional-linux-arm64.tar.gz" "$temporary/missing"
if python3 "$updater" "$template" "0.6.3" "$commit" "$temporary" 2>"$temporary/error"; then
  echo "The pin update succeeded with a missing arm64 archive." >&2
  exit 1
fi
grep -Fq intentional-linux-arm64.tar.gz "$temporary/error"
cmp "$expected" "$template"
mv "$temporary/missing" "$temporary/intentional-linux-arm64.tar.gz"

if python3 "$updater" "$template" "0.6.3-rc.1" "$commit" "$temporary" 2>"$temporary/error"; then
  echo "The updater accepted a prerelease version." >&2
  exit 1
fi
grep -Fq 'expected a stable Intentional version tag' "$temporary/error"
cmp "$expected" "$template"
echo "Template pin checks passed with and without bootstrap, on repeat, and with a missing archive or prerelease."


# Model GitHub's PR operations while using real git clones and pushes.
mkdir "$temporary/bin"
cat >"$temporary/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

printf '%s %s\n' "$1" "$2" >>"$MOCK_DIR/calls"
case "$1 $2" in
  'pr list')
    if [[ -n ${RACE_REF:-} ]]; then
      git --git-dir="$RACE_REMOTE" update-ref "$RACE_REF" "$RACE_COMMIT"
    fi
    if [[ -f "$MOCK_DIR/pr.json" ]]; then cat "$MOCK_DIR/pr.json"; fi
    ;;
  'pr create')
    if [[ ${FAIL_PR:-} == 1 ]]; then
      echo 'Injected PR creation failure.' >&2
      exit 1
    fi
    printf '%s\n' "$@" >"$MOCK_DIR/create-arguments"
    draft=false
    for arg in "$@"; do
      if [[ "$arg" == --draft ]]; then draft=true; fi
    done
    jq -n --argjson draft "$draft" '{url: "https://example.invalid/pull/1", isDraft: $draft}' >"$MOCK_DIR/pr.json"
    jq -r .url "$MOCK_DIR/pr.json"
    ;;
  'pr ready')
    test "$3" = --undo
    jq '.isDraft = true' "$MOCK_DIR/pr.json" >"$MOCK_DIR/draft.json"
    mv "$MOCK_DIR/draft.json" "$MOCK_DIR/pr.json"
    ;;
  *) printf 'Unexpected gh arguments: %s\n' "$*" >&2; exit 1 ;;
esac
STUB
chmod +x "$temporary/bin/gh"
export PATH="$temporary/bin:$PATH"
export MOCK_DIR="$temporary"
export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=wyrd-company/intentional-cli
export GITHUB_STEP_SUMMARY="$temporary/summary"
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.invalid

remote="$temporary/release-template.git"
editor="$temporary/editor"
pin_path=templates/release-chain/template.yml
branch="automation/intentional-pin/$version"
git init -q --bare --initial-branch=main "$remote"
git clone -q "$remote" "$editor"
mkdir -p "$editor/$(dirname "$pin_path")"
sed -e '/# Bootstrap is complete./c\    bootstrap_repository: wyrd-company/intentional' \
  -e 's/"0.6.2" #/"0.5.1" #/' "$template" >"$editor/$pin_path"
git -C "$editor" add -- "$pin_path"
git -C "$editor" commit -qm 'Add the bootstrap template'
git -C "$editor" push -q origin main

prepare_run() (
  # Actions checks out only the current default branch into a fresh directory
  # per run, so the pin branch is not a local ref the push can lease against.
  local checkout="$1"
  git clone -q --single-branch "$remote" "$checkout"
  cd "$checkout"
  python3 "$updater" "$pin_path" "$version" "$commit" "$temporary" >"$temporary/bootstrap"
  git add -- "$pin_path"
  git commit -qm 'Pin Intentional'
)

open_pr() (
  cd "$1"
  "$root/scripts/release/open-template-pin-pr.sh" "$version" "$commit" "$(cat "$temporary/bootstrap")"
)

assert_branch() {
  local published main
  published="$(git --git-dir="$remote" rev-parse "$branch^")"
  main="$(git --git-dir="$remote" rev-parse main)"
  test "$published" = "$main"
  test "$(git --git-dir="$remote" diff --name-only main "$branch")" = "$pin_path"
}

fresh="$temporary/fresh"
prepare_run "$fresh"
if FAIL_PR=1 open_pr "$fresh" >"$temporary/failure" 2>&1; then
  echo "The pin step did not report the PR creation failure." >&2
  exit 1
fi
grep -Fq 'Injected PR creation failure.' "$temporary/failure"
assert_branch
test ! -e "$temporary/pr.json"

# Move the default branch and add an unrelated commit to the leftover branch.
printf '\n# Keep this change from the default branch.\n' >>"$editor/$pin_path"
git -C "$editor" add -- "$pin_path"
git -C "$editor" commit -qm 'Change the upstream template'
git -C "$editor" push -q origin main
git -C "$editor" fetch -q origin "$branch"
git -C "$editor" switch -q -c extra FETCH_HEAD
touch "$editor/extra-file"
git -C "$editor" add -- extra-file
git -C "$editor" commit -qm 'Add a file on the leftover automation branch'
git -C "$editor" push -q origin "HEAD:refs/heads/$branch"

retry="$temporary/retry"
prepare_run "$retry"
open_pr "$retry"
assert_branch
grep -Fxq '# Keep this change from the default branch.' < <(git --git-dir="$remote" show "$branch:$pin_path")
grep -Fxq -- --draft "$temporary/create-arguments"
grep -Fq 'Before merging this draft, remove' "$temporary/create-arguments"
grep -Fq 'data.intentional.bootstrap_repository' "$temporary/create-arguments"
jq -e '.isDraft' "$temporary/pr.json" >/dev/null

# Reuse the open PR, and move it back to draft if someone marked it ready.
jq '.isDraft = false' "$temporary/pr.json" >"$temporary/ready.json"
mv "$temporary/ready.json" "$temporary/pr.json"
existing="$temporary/existing"
prepare_run "$existing"
open_pr "$existing"
assert_branch
jq -e '.isDraft' "$temporary/pr.json" >/dev/null
test "$(grep -c '^pr create$' "$temporary/calls")" -eq 2
test "$(grep -c '^pr ready$' "$temporary/calls")" -eq 1

# Once the default branch has no bootstrap override, open a reviewable PR.
git -C "$editor" switch -q main
sed -i '/^    bootstrap_repository:/d' "$editor/$pin_path"
git -C "$editor" add -- "$pin_path"
git -C "$editor" commit -qm 'Remove the bootstrap override'
git -C "$editor" push -q origin main
rm "$temporary/pr.json"
version=0.6.3
branch="automation/intentional-pin/$version"
ready="$temporary/ready"
prepare_run "$ready"
open_pr "$ready"
assert_branch
jq -e '.isDraft | not' "$temporary/pr.json" >/dev/null
echo "Template pin retries rebuilt from the current default branch and reused the open PR."

# A writer moving the ref between ls-remote and push must win the lease.
rm "$temporary/pr.json"
version=0.6.4
branch="automation/intentional-pin/$version"
racing="$temporary/racing"
prepare_run "$racing"
main="$(git --git-dir="$remote" rev-parse main)"
if RACE_REMOTE="$remote" RACE_REF="refs/heads/$branch" RACE_COMMIT="$main" \
  open_pr "$racing" >"$temporary/race" 2>&1; then
  echo "The pin step overwrote a concurrently created branch." >&2
  exit 1
fi
grep -Fq 'stale info' "$temporary/race"
test "$(git --git-dir="$remote" rev-parse "$branch")" = "$main"
test ! -e "$temporary/pr.json"
echo "Template pin pushes respected a lease changed by a concurrent writer."
