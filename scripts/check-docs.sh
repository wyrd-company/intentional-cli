#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---

set -euo pipefail

# docs/user/ holds only the wyrd.foo manifest and its images, checked by
# wyrd.foo's own validator.
bash scripts/check-wyrd-foo-manifest.sh

# The README shows the demo; docs:demo regenerates it from docs/demo.tape.
test -f docs/assets/demo.gif
gifsicle --info docs/assets/demo.gif >/dev/null
test "$(wc -c < docs/assets/demo.gif)" -le 3145728

test "$(rg -c '^Output docs/assets/demo.gif$' docs/demo.tape)" = "1"
test "$(rg -c '^Set (Shell|FontSize|Width|Height|Theme|Padding|TypingSpeed)' docs/demo.tape)" -ge "7"

bash scripts/check-retired-terms.sh
