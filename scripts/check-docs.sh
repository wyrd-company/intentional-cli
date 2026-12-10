#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---

set -euo pipefail

# The user docs, and the metadata the docs release published, live on
# intentional.foo. Nothing here publishes from docs/user/.
if [[ -e docs/user ]]; then
  echo "User docs belong in wyrd-company/intentional.foo, not docs/user/." >&2
  exit 1
fi

# The README shows the demo; docs:demo regenerates it from docs/demo.tape.
test -f docs/assets/demo.gif
gifsicle --info docs/assets/demo.gif >/dev/null
test "$(wc -c < docs/assets/demo.gif)" -le 3145728

test "$(rg -c '^Output docs/assets/demo.gif$' docs/demo.tape)" = "1"
test "$(rg -c '^Set (Shell|FontSize|Width|Height|Theme|Padding|TypingSpeed)' docs/demo.tape)" -ge "7"

bash scripts/check-retired-terms.sh
