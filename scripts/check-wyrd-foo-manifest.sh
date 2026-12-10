#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---
# Check the wyrd.foo manifest in ROOT (default: this repository).
#
# docs/user/ may hold only docs.yml and regular image files under
# docs/user/assets/: wyrd.foo's publisher reads the manifest from that path
# alone, and the user docs live on intentional.foo. The manifest itself is
# checked by wyrd.foo's own validator, at the ref publish-wyrd-foo.yml pins,
# so this check accepts exactly what the release hook's publisher will.
#
# The validator is downloaded once per pinned ref into
# $INTENTIONAL_WYRD_FOO_CACHE (default ~/.cache/intentional-cli/wyrd.foo).
# It needs Node.js 22.23.4 or later, npm and jq; npm runs the pnpm version
# wyrd.foo pins. It reads no secrets and runs offline against ROOT.

set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="$(cd "${1:-$repo}" && pwd)"

# --- The folder: docs.yml and image files, nothing else. ---------------------
# Read Git's index, which is what a commit and so the publisher see, not the
# filesystem: a symbolic link or submodule anywhere on the way to docs/user/,
# at it or below it shows up as an entry with its own mode.
problems=()
manifest_found=false
while IFS= read -r -d '' entry; do
  mode="${entry%% *}"
  path="${entry#*$'\t'}"
  case "$path" in
    docs | docs/user | docs/user/assets)
      problems+=("$path is not a folder in Git (mode $mode)")
      continue
      ;;
    docs/user/*) ;;
    *) continue ;;
  esac
  if [[ "$mode" != 100644 && "$mode" != 100755 ]]; then
    problems+=("$path is not a regular file in Git (mode $mode; 120000 is a symbolic link, 160000 a submodule)")
  elif [[ "$path" == docs/user/docs.yml ]]; then
    manifest_found=true
  elif [[ "$path" == docs/user/assets/* && "${path,,}" =~ \.(svg|png|jpe?g|gif|webp|avif|ico)$ ]]; then
    :
  else
    problems+=("$path is neither docs/user/docs.yml nor an image under docs/user/assets/")
  fi
done < <(git -C "$root" ls-files --stage -z -- docs)
[[ "$manifest_found" == true ]] || problems+=("docs/user/docs.yml is not a regular file in Git's index")
if (( ${#problems[@]} > 0 )); then
  printf 'docs/user/: %s\n' "${problems[@]}" >&2
  echo "docs/user/ holds only the wyrd.foo manifest and its images. User docs belong in wyrd-company/intentional.foo." >&2
  exit 1
fi

# --- The manifest: wyrd.foo's validator at the pinned ref. -------------------
# The announcement job's whole `uses` value, parsed as YAML: wyrd.foo's
# publish-docs.yml at exactly one commit SHA or one vX.Y.Z tag.
workflow="$root/.github/workflows/publish-wyrd-foo.yml"
# yq does the match on the exact value: shell command substitution would strip
# trailing newlines, such as the one a folded (>) scalar ends with.
pin="$(yq -r '.jobs.announce.uses | select(tag == "!!str" and test("^wyrd-company/wyrd\\.foo/\\.github/workflows/publish-docs\\.yml@([0-9a-f]{40}|v[0-9]+\\.[0-9]+\\.[0-9]+)$")) | sub("^[^@]*@"; "")' "$workflow")"
if [[ -z "$pin" ]]; then
  echo "$workflow: jobs.announce.uses must be wyrd-company/wyrd.foo/.github/workflows/publish-docs.yml@ a 40-character commit SHA or a vX.Y.Z tag, not: $(yq -o=json '.jobs.announce.uses' "$workflow")" >&2
  exit 1
fi
cache="${INTENTIONAL_WYRD_FOO_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/intentional-cli/wyrd.foo}"
validator="$cache/$pin"
if [[ ! -f "$validator/.installed" ]]; then
  mkdir -p "$cache"
  staging="$(mktemp -d "$cache/download.XXXXXX")"
  trap 'rm -rf "$staging"' EXIT
  curl --fail --silent --show-error --location "https://codeload.github.com/wyrd-company/wyrd.foo/tar.gz/$pin" | tar -xz -C "$staging" --strip-components=1
  # The pnpm version wyrd.foo pins in its packageManager field, run through npm.
  package_manager="$(jq -r .packageManager "$staging/package.json")"
  (cd "$staging" && npm exec --yes --package="$package_manager" -- pnpm install --frozen-lockfile --ignore-scripts >/dev/null)
  touch "$staging/.installed"
  rm -rf "$validator"
  mv "$staging" "$validator"
  trap - EXIT
fi
(cd "$validator" && node publisher/cli.ts validate "$root" --offline --owner wyrd-company/intentional-cli)
