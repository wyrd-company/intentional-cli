#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---

set -euo pipefail

# The user docs live on intentional.foo. docs/user/ keeps only what the
# release chain still reads: docs.yml, its assets, and the generated
# CHANGELOG.md, which release-plan and tag validation check.
if compgen -G 'docs/user/*.md' | grep -v '^docs/user/CHANGELOG.md$'; then
  echo "User docs pages belong in wyrd-company/intentional.foo, not docs/user/." >&2
  exit 1
fi

test "$(yq -r '.products | keys | join(",")' docs/user/docs.yml)" = "intentional"
test "$(yq -r '.products.intentional.name' docs/user/docs.yml)" = "intentional"

# Every asset a product field names is listed, and every listed asset exists.
for field in logo logo-dark favicon social-image; do
  path="$(yq -r ".products.intentional.\"$field\"" docs/user/docs.yml)"
  yq -e ".assets[] | select(. == \"$path\")" docs/user/docs.yml >/dev/null
done
for asset in $(yq -r '.assets[]' docs/user/docs.yml); do
  test -f "docs/user/$asset"
done

test -f docs/user/assets/demo.gif
gifsicle --info docs/user/assets/demo.gif >/dev/null
test "$(wc -c < docs/user/assets/demo.gif)" -le 3145728

test "$(rg -c '^Output docs/user/assets/demo.gif$' docs/demo.tape)" = "1"
test "$(rg -c '^Set (Shell|FontSize|Width|Height|Theme|Padding|TypingSpeed)' docs/demo.tape)" -ge "7"

bash scripts/check-retired-terms.sh
