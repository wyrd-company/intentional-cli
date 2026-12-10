#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---

set -euo pipefail

# The user docs live on intentional.foo. docs/user/ holds only the wyrd.foo
# manifest, docs.yml, and the images it lists, because wyrd.foo's publisher
# reads the manifest from that path alone. It announces intentional as an
# external product, so it has no pages and none of a full product's fields.
manifest=docs/user/docs.yml
test "$(yq -r '.products | keys | join(",")' "$manifest")" = "intentional"
yq -e '.products.intentional.external.site | test("^https://")' "$manifest" >/dev/null
for field in docs-version blurb highlights media nav featured; do
  if yq -e ".products.intentional | has(\"$field\")" "$manifest" >/dev/null 2>&1; then
    echo "$manifest: an external product has no $field." >&2
    exit 1
  fi
done
if yq -e '.products.intentional.kinds[] | has("install")' "$manifest" >/dev/null 2>&1; then
  echo "$manifest: an external product names its kinds without install blocks." >&2
  exit 1
fi
for field in logo logo-dark favicon social-image; do
  image="$(yq -r ".products.intentional.\"$field\" // \"\"" "$manifest")"
  [[ -z "$image" ]] || yq -e ".assets[] | select(. == \"$image\")" "$manifest" >/dev/null
done
expected="$( { echo docs.yml; yq -r '.assets[]' "$manifest"; } | sort)"
actual="$(cd docs/user && find . -type f | sed 's|^\./||' | sort)"
if [[ "$actual" != "$expected" ]]; then
  echo "docs/user/ must hold exactly docs.yml and the assets it lists. User docs belong in wyrd-company/intentional.foo." >&2
  diff <(echo "$expected") <(echo "$actual") >&2 || true
  exit 1
fi

# The README shows the demo; docs:demo regenerates it from docs/demo.tape.
test -f docs/assets/demo.gif
gifsicle --info docs/assets/demo.gif >/dev/null
test "$(wc -c < docs/assets/demo.gif)" -le 3145728

test "$(rg -c '^Output docs/assets/demo.gif$' docs/demo.tape)" = "1"
test "$(rg -c '^Set (Shell|FontSize|Width|Height|Theme|Padding|TypingSpeed)' docs/demo.tape)" -ge "7"

bash scripts/check-retired-terms.sh
