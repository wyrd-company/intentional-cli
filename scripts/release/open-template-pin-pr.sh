#!/usr/bin/env bash
set -euo pipefail

version=${1:?expected a release version}
action_commit=${2:?expected an Action commit}
bootstrap=${3:?expected the bootstrap state}
base=$(git symbolic-ref --short HEAD)
branch="automation/intentional-pin/$version"
ref="refs/heads/$branch"
repo=wyrd-company/intentional-release

# HEAD is the pin commit made on the default branch checked out for this run.
# Read the old automation tip explicitly so a concurrent push cannot be lost.
remote=$(git ls-remote --refs origin "$ref")
lease=${remote%%$'\t'*}
pr=$(gh pr list --repo "$repo" --head "$branch" --base "$base" --state open --json url,isDraft --jq '.[0] // empty')
url=$(jq -r '.url // empty' <<<"$pr")
args=()
if [[ "$bootstrap" == true ]]; then
  args+=(--draft)
  if [[ -n "$url" && $(jq -r .isDraft <<<"$pr") == false ]]; then
    gh pr ready --undo --repo "$repo" "$url"
  fi
fi

# Use the App token through gh's credential helper for this command only.
GIT_TERMINAL_PROMPT=0 git -c credential.https://github.com.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  push "--force-with-lease=$ref:$lease" origin "HEAD:$ref"

if [[ -z "$url" ]]; then
  release_url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/releases/tag/$version"
  body="Install [Intentional $version]($release_url) using Action commit $action_commit and SHA-256 digests computed from its verified published Linux archives."
  if [[ "$bootstrap" == true ]]; then
    body+=$'\n\n'
    # shellcheck disable=SC2016 # Keep Markdown backticks literal.
    body+='Before merging this draft, remove `data.intentional.bootstrap_repository` in this pull request so the template downloads the new version from `wyrd-company/intentional-cli`. Retry rebuilds the automation branch from the default branch, so apply that edit after the final retry.'
  fi
  url=$(gh pr create --repo "$repo" --base "$base" --head "$branch" "${args[@]}" \
    --title "chore(release): pin Intentional $version" --body "$body")
fi
printf 'Template pin pull request: %s\n' "$url" >>"$GITHUB_STEP_SUMMARY"
