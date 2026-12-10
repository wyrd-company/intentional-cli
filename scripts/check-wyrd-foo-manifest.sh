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
# checked by wyrd.foo's own validator, at the commit publish-wyrd-foo.yml pins,
# so this check accepts exactly what the release hook's publisher will.
#
# The validator is downloaded once per pinned commit into
# $INTENTIONAL_WYRD_FOO_CACHE (default ~/.cache/intentional-cli/wyrd.foo).
# It needs Node.js 22.23.4 or later, npm and jq; npm runs the pnpm version
# wyrd.foo pins. It reads no secrets and runs offline against ROOT.

set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
root="$(cd "${1:-$repo}" && pwd)"
user="$root/docs/user"

# --- The folder: docs.yml and image files, nothing else. ---------------------
problems=()
while IFS= read -r -d '' entry; do
  relative="${entry#"$root/"}"
  if [[ -L "$entry" ]]; then
    problems+=("$relative is a symbolic link")
  elif [[ -d "$entry" ]]; then
    [[ "$relative" == docs/user || "$relative" == docs/user/assets || "$relative" == docs/user/assets/* ]] || problems+=("$relative is a folder outside docs/user/assets/")
  elif [[ ! -f "$entry" ]]; then
    problems+=("$relative is not a regular file")
  elif [[ "$relative" == docs/user/docs.yml ]]; then
    :
  elif [[ "$relative" == docs/user/assets/* && "${relative,,}" =~ \.(svg|png|jpe?g|gif|webp|avif|ico)$ ]]; then
    :
  else
    problems+=("$relative is neither docs/user/docs.yml nor an image under docs/user/assets/")
  fi
done < <(find "$user" -mindepth 1 -print0)
[[ -f "$user/docs.yml" && ! -L "$user/docs.yml" ]] || problems+=("docs/user/docs.yml is missing")
if (( ${#problems[@]} > 0 )); then
  printf 'docs/user/: %s\n' "${problems[@]}" >&2
  echo "docs/user/ holds only the wyrd.foo manifest and its images. User docs belong in wyrd-company/intentional.foo." >&2
  exit 1
fi

# --- The manifest: wyrd.foo's validator at the pinned commit. ----------------
workflow="$repo/.github/workflows/publish-wyrd-foo.yml"
pins="$(sed -n 's|^ *uses: wyrd-company/wyrd\.foo/\.github/workflows/publish-docs\.yml@\([0-9a-f]\{40\}\)\b.*$|\1|p' "$workflow")"
if [[ "$(wc -l <<<"$pins")" != 1 || -z "$pins" ]]; then
  echo "$workflow must pin wyrd.foo's publish-docs.yml to exactly one commit SHA." >&2
  exit 1
fi
cache="${INTENTIONAL_WYRD_FOO_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/intentional-cli/wyrd.foo}"
validator="$cache/$pins"
if [[ ! -f "$validator/.installed" ]]; then
  mkdir -p "$cache"
  staging="$(mktemp -d "$cache/download.XXXXXX")"
  trap 'rm -rf "$staging"' EXIT
  curl --fail --silent --show-error --location "https://codeload.github.com/wyrd-company/wyrd.foo/tar.gz/$pins" | tar -xz -C "$staging" --strip-components=1
  # The pnpm version wyrd.foo pins in its packageManager field, run through npm.
  package_manager="$(jq -r .packageManager "$staging/package.json")"
  (cd "$staging" && npm exec --yes --package="$package_manager" -- pnpm install --frozen-lockfile --ignore-scripts >/dev/null)
  touch "$staging/.installed"
  rm -rf "$validator"
  mv "$staging" "$validator"
  trap - EXIT
fi
(cd "$validator" && node publisher/cli.ts validate "$root" --offline --owner wyrd-company/intentional-cli)
