#!/usr/bin/env bash
# ---
# relationships:
#   validates: intent-driven-polyglot-release
# ---

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
action="$root/action.yml"
temporary="$(mktemp -d)"
server_pid=
cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" || true
  fi
  rm -rf "$temporary"
}
trap cleanup EXIT

fail() {
  echo "action install check failed: $*" >&2
  exit 1
}

case "$(uname -m)" in
  x86_64) asset=intentional-linux-x86_64.tar.gz ;;
  aarch64|arm64) asset=intentional-linux-arm64.tar.gz ;;
  *) fail "unsupported test architecture" ;;
esac

default="$(yq '.inputs.intentional-version.default' "$action")"
install_step='.runs.steps[] | select(.id == "install")'
[[ "$(yq "$install_step | has(\"if\")" "$action")" == "false" ]] ||
  fail "install step must run for every command"
[[ "$(yq "$install_step | .env | keys | sort | join(\",\")" "$action")" == "REQUESTED_CHECKSUM,REQUESTED_VERSION" ]] ||
  fail "install step must receive only version and checksum inputs"
# Inputs reach a step's script only through env, so no script can branch on
# an input, such as skipping the install when command is none.
[[ "$(yq '[.runs.steps[] | select(has("run")) | .run | select(test("\\$\\{\\{"))] | length' "$action")" == "0" ]] ||
  fail "no step script may contain a GitHub expression; pass inputs through env"
# Downloads must stay bounded: a slow connect, a stalled transfer or a long
# Retry-After cannot hold the step for long. Each bound appears once with its
# value, so no later option on the same curl can override it.
yq "$install_step | .run" "$action" | python3 -c '
import re, shlex, sys
script = re.sub(r"\\\n\s*", " ", sys.stdin.read())
downloads = [shlex.split(line) for line in script.splitlines() if line.strip().startswith("curl ")]
bounds = {"--connect-timeout": "20", "--max-time": "300", "--retry-max-time": "120", "--retry": "5"}
ok = len(downloads) >= 1
for args in downloads:
    for option, value in bounds.items():
        at = [i for i, arg in enumerate(args) if arg == option]
        ok = ok and len(at) == 1 and args[at[0] + 1] == value
    ok = ok and not any(re.match(r"-[^-]*m", arg) or "=" in arg and arg.split("=")[0] in bounds for arg in args)
sys.exit(0 if ok else 1)
' || fail "every download must set --connect-timeout 20, --max-time 300, --retry-max-time 120 and --retry 5 exactly once"
mapping="$(yq '.runs.steps[] | select(.id == "install") | .env.REQUESTED_VERSION' "$action")"
[[ "$mapping" == "\${{ inputs.intentional-version }}" ]] ||
  fail "install step must receive the intentional-version input"
digest_default="$(yq '.inputs.archive-sha256.default' "$action")"
[[ "$digest_default" == "" && "$(yq '.inputs.archive-sha256.required' "$action")" == "false" ]] ||
  fail "archive-sha256 must be optional and default to empty"
digest_mapping="$(yq '.runs.steps[] | select(.id == "install") | .env.REQUESTED_CHECKSUM' "$action")"
[[ "$digest_mapping" == "\${{ inputs.archive-sha256 }}" ]] ||
  fail "install step must receive the archive-sha256 input"
yq '.runs.steps[] | select(.id == "install") | .run' "$action" >"$temporary/install.sh"
yq '.runs.steps[] | select(.id == "run") | .run' "$action" >"$temporary/run.sh"
version="$(python3 -c 'import sys, tomllib; print(tomllib.load(sys.stdin.buffer)["workspace"]["package"]["version"])' <"$root/Cargo.toml")"
releases=https://github.com/wyrd-company/intentional-cli/releases

mkdir -p "$temporary/bin" "$temporary/workspace" "$temporary/${asset%.tar.gz}"
printf '[workspace.package]\nversion = "0.0.0"\n' >"$temporary/workspace/Cargo.toml"
printf '#!/usr/bin/env bash\necho "downloaded fixture"\n' >"$temporary/${asset%.tar.gz}/intentional"
tar -czf "$temporary/$asset" -C "$temporary" "${asset%.tar.gz}/intentional"
(cd "$temporary" && sha256sum "$asset" >SHA256SUMS)

# Limit PATH to the install step's tools, a fake curl and an optional binary.
for tool in bash uname awk mktemp rm sha256sum cut mkdir tar gzip mv chmod cp; do
  ln -s "$(command -v "$tool")" "$temporary/bin/$tool"
done
cat >"$temporary/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
destination="${@: -2:1}"
url="${@: -1}"
printf '%s\n' "$url" >>"$DOWNLOAD_LOG"
case "$url" in
  "$RELEASE_BASE/SHA256SUMS"|"$RELEASE_BASE/$ASSET")
    if [[ -n "$RETRY_TEST_URL" ]]; then
      # Keep the Action's retry options and send the request to the loopback
      # fixture. The outer timeout keeps an unbounded retry from hanging the test.
      exec "$REAL_TIMEOUT" 10 "$REAL_CURL" "${@:1:$#-1}" --noproxy '*' --proto '=http' --max-time 5 \
        "$RETRY_TEST_URL/${url##*/}"
    fi
    cp "$FIXTURE_DIR/${url##*/}" "$destination"
    ;;
  *) echo "Unexpected download: $url" >&2; exit 1 ;;
esac
EOF
cat >"$temporary/intentional-stub" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == "--version" ]] || exit 1
printf '%s\n' "$*" >"$VERSION_LOG"
if [[ "$STUB_VERSION_BEHAVIOR" != silent ]]; then
  printf 'intentional %s\n' "$STUB_VERSION"
fi
[[ "$STUB_VERSION_BEHAVIOR" != fail ]]
EOF
chmod +x "$temporary/bin/curl" "$temporary/intentional-stub"
real_curl="$(command -v curl)"
real_timeout="$(command -v timeout)"

run_install() {
  local requested="$1" installed="$2" release_base="$3"
  : >"$temporary/download.log"
  : >"$temporary/version.log"
  : >"$temporary/github-path"
  rm -rf "$temporary/runner"
  mkdir "$temporary/runner"
  rm -f "$temporary/bin/intentional"
  if [[ -n "$installed" ]]; then
    ln -s "$temporary/intentional-stub" "$temporary/bin/intentional"
  fi
  (
    cd "$temporary/workspace"
    env -i PATH="$temporary/bin" REQUESTED_VERSION="$requested" \
      REQUESTED_CHECKSUM="${5:-$digest_default}" \
      GITHUB_ACTION_PATH="${4:-$root}" GITHUB_PATH="$temporary/github-path" \
      TMPDIR="$temporary" RUNNER_TEMP="$temporary/runner" \
      RELEASE_BASE="$release_base" ASSET="$asset" FIXTURE_DIR="$temporary" \
      REAL_CURL="$real_curl" REAL_TIMEOUT="$real_timeout" RETRY_TEST_URL="${RETRY_TEST_URL:-}" \
      DOWNLOAD_LOG="$temporary/download.log" VERSION_LOG="$temporary/version.log" \
      STUB_VERSION="$installed" STUB_VERSION_BEHAVIOR="${STUB_VERSION_BEHAVIOR:-normal}" \
      bash "$temporary/install.sh"
  )
}

assert_reuse() {
  local output
  output="$(run_install "$1" "$2" "" "${3:-$root}")" || fail "matching version exited unsuccessfully"
  [[ "$output" == "Using intentional $2 from PATH." && -s "$temporary/version.log" ]] ||
    fail "install step did not report using intentional $2 from PATH"
  [[ ! -s "$temporary/download.log" && ! -s "$temporary/github-path" ]] ||
    fail "matching version downloaded a new binary"
}

assert_download() {
  local output install_dir expected_downloads digest="${6:-$digest_default}"
  output="$(run_install "$1" "$2" "$3" "${5:-$root}" "$digest")" || fail "$4 did not install the fixture"
  [[ "$output" == "Downloading intentional "* ]] || fail "$4 did not log the download"
  expected_downloads="$3/$asset"
  if [[ -z "$digest" ]]; then
    expected_downloads="$(printf '%s\n' "$3/SHA256SUMS" "$3/$asset")"
  fi
  [[ "$(cat "$temporary/download.log")" == "$expected_downloads" ]] ||
    fail "$4 requested unexpected download URLs"
  install_dir="$(cat "$temporary/github-path")"
  [[ "$install_dir" == "$temporary/runner/intentional/bin" ]] ||
    fail "$4 did not add the installation to PATH"
  [[ "$("$install_dir/intentional")" == "downloaded fixture" ]] ||
    fail "$4 did not install the release binary"
}

assert_reuse "$default" "$version"
assert_download "$default" "0.0.0" "$releases/download/$version" "different installed version"
assert_download "$default" "${version}0" "$releases/download/$version" "longer installed version"
assert_download "$default" "" "$releases/download/$version" "missing binary"
STUB_VERSION_BEHAVIOR=fail assert_download "$default" "$version" "$releases/download/$version" "failed version probe"
[[ -s "$temporary/version.log" ]] || fail "the failing version probe was not run"
STUB_VERSION_BEHAVIOR=silent assert_download "$default" "$version" "$releases/download/$version" "silent version probe"
[[ -s "$temporary/version.log" ]] || fail "the silent version probe was not run"

# Explicit inputs still work without reading an Action manifest.
assert_reuse "1.2.3" "1.2.3" "$temporary"
assert_download "1.2.3" "$version" "$releases/download/1.2.3" "pinned version" "$temporary"
assert_download "latest" "$version" "$releases/latest/download" "latest" "$temporary"
[[ ! -s "$temporary/version.log" ]] || fail "latest queried the installed version"

mkdir "$temporary/prerelease action"
printf '[package]\nversion = "9.8.7"\n[workspace.package]\nversion = "1.2.3-beta.1"\n' >"$temporary/prerelease action/Cargo.toml"
assert_reuse "$default" "1.2.3-beta.1" "$temporary/prerelease action"

fixture_digest="$(cut -d' ' -f1 "$temporary/SHA256SUMS")"
assert_download "1.2.3" "1.2.3" "$releases/download/1.2.3" "caller-supplied digest" "$temporary" "${fixture_digest^^}"
[[ ! -s "$temporary/version.log" ]] || fail "caller-supplied digest queried the installed version"

assert_download "$default" "$version" "$releases/download/$version" "caller-supplied digest on the default version" "$root" "$fixture_digest"
[[ ! -s "$temporary/version.log" ]] || fail "caller-supplied digest on the default version queried the installed version"
assert_download "latest" "" "$releases/latest/download" "caller-supplied digest on latest" "$temporary" "$fixture_digest"

# The release's own manifest still matches this archive. The caller's
# mismatching digest must win on every route, even with the requested
# version on PATH.
printf -v wrong_digest '%064d' 0
assert_digest_mismatch() {
  local requested="$1" installed="$2" release_base="$3" action_path="$4" label="$5" output
  if output="$(run_install "$requested" "$installed" "$release_base" "$action_path" "$wrong_digest" 2>&1)"; then
    fail "$label: download with a mismatching caller-supplied digest was accepted"
  fi
  [[ "$output" == *"Checksum verification failed for $asset."* ]] ||
    fail "$label: caller-supplied mismatch did not fail at checksum verification"
  [[ "$(cat "$temporary/download.log")" == "$release_base/$asset" ]] ||
    fail "$label: caller-supplied mismatch requested unexpected download URLs"
  [[ ! -s "$temporary/version.log" ]] ||
    fail "$label: caller-supplied mismatch queried the installed version"
  [[ ! -e "$temporary/runner/intentional" && ! -s "$temporary/github-path" ]] ||
    fail "$label: caller-supplied mismatch installed a binary"
}
release_base="$releases/download/1.2.3"
assert_digest_mismatch "1.2.3" "1.2.3" "$release_base" "$temporary" "pinned version"
assert_digest_mismatch "$default" "$version" "$releases/download/$version" "$root" "default version"
assert_digest_mismatch "latest" "$version" "$releases/latest/download" "$temporary" "latest"

run_install_only() {
  run_install "1.2.3" "1.2.3" "$release_base" "$temporary" "$1" || return
  local install_dir
  install_dir="$(cat "$temporary/github-path")"
  env -i PATH="$install_dir:$temporary/bin" INPUT_COMMAND=none \
    GITHUB_OUTPUT="$temporary/output" bash "$temporary/run.sh"
}

output="$(run_install_only "$fixture_digest")" || fail "install-only mode rejected a matching digest"
[[ "$output" == "Downloading intentional 1.2.3 from GitHub Releases." &&
   "$(cat "$temporary/download.log")" == "$release_base/$asset" &&
   ! -s "$temporary/version.log" && ! -e "$temporary/output" ]] ||
  fail "install-only mode must download the verified archive without running a command"
install_dir="$(cat "$temporary/github-path")"
[[ "$install_dir" == "$temporary/runner/intentional/bin" &&
   "$("$install_dir/intentional")" == "downloaded fixture" ]] ||
  fail "install-only mode did not add the verified binary to PATH"

if output="$(run_install_only "$wrong_digest" 2>&1)"; then
  fail "install-only mode accepted a mismatching caller-supplied digest"
fi
[[ "$output" == *"Checksum verification failed for $asset."* &&
   ! -e "$temporary/runner/intentional" && ! -s "$temporary/github-path" ]] ||
  fail "a mismatching digest must stop install-only mode before installing the binary"

# A 404 on the first request tests --retry-all-errors for each download.
# In the mismatch case, a second request would return the correct archive.
python3 - "$temporary" <<'PY' &
from collections import Counter
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sys

fixture = Path(sys.argv[1])
requests = Counter()

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        scenario, name = self.path.lstrip("/").split("/")
        requests[self.path] += 1
        with (fixture / "http.log").open("a") as log:
            log.write(self.path + "\n")
        first = requests[self.path] == 1
        if scenario == "retry" and first:
            self.send_error(404)
            return
        if scenario == "throttle":
            self.send_response(503)
            self.send_header("Retry-After", "180")
            self.end_headers()
            return
        body = (fixture / name).read_bytes()
        if scenario == "mismatch" and first:
            body += b"corrupt"
        self.send_response(200)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        pass

with HTTPServer(("127.0.0.1", 0), Handler) as server:
    (fixture / "http-port").write_text(str(server.server_port))
    server.serve_forever()
PY
server_pid=$!
for ((attempt = 0; attempt < 100; attempt++)); do
  [[ -s "$temporary/http-port" ]] && break
  sleep 0.05
done
[[ -s "$temporary/http-port" ]] || fail "retry fixture server did not start"
retry_url="http://127.0.0.1:$(cat "$temporary/http-port")"
RETRY_TEST_URL="$retry_url/retry" assert_download "1.2.3" "" "$release_base" "transient HTTP failure" "$temporary"
[[ "$(cat "$temporary/http.log")" == "$(printf '%s\n' /retry/SHA256SUMS /retry/SHA256SUMS "/retry/$asset" "/retry/$asset")" ]] ||
  fail "curl must retry both the manifest and the archive after a transient HTTP failure"

: >"$temporary/http.log"
if output="$(RETRY_TEST_URL="$retry_url/mismatch" run_install_only "$fixture_digest" 2>&1)"; then
  fail "a checksum mismatch was retried into a successful install"
fi
[[ "$output" == *"Checksum verification failed for $asset."* &&
   "$(cat "$temporary/http.log")" == "/mismatch/$asset" &&
   ! -e "$temporary/runner/intentional" && ! -s "$temporary/github-path" ]] ||
  fail "the mismatching archive must fail verification after exactly one download"

# A server that keeps asking for a 180-second wait must not hold the step:
# --retry-max-time gives up at once, and the install fails closed even when
# curl reports success without writing the file.
for digest in "" "$fixture_digest"; do
  : >"$temporary/http.log"
  started="$EPOCHSECONDS"
  if RETRY_TEST_URL="$retry_url/throttle" run_install "1.2.3" "" "$release_base" "$temporary" "$digest" >/dev/null 2>&1; then
    fail "a throttled download was installed (digest ${digest:-from SHA256SUMS})"
  fi
  (( EPOCHSECONDS - started < 8 )) ||
    fail "a long Retry-After held the download (digest ${digest:-from SHA256SUMS})"
  [[ -s "$temporary/http.log" && ! -e "$temporary/runner/intentional" && ! -s "$temporary/github-path" ]] ||
    fail "a throttled download must reach the server and install nothing (digest ${digest:-from SHA256SUMS})"
done

# The last input is a literal shell command that the Action must reject.
# shellcheck disable=SC2016
for malformed in "sha256:$fixture_digest" "${fixture_digest:1}" "${fixture_digest}0" \
  "g${fixture_digest:1}" " $fixture_digest" "$fixture_digest"$'\n' '$(touch pwned)'; do
  if output="$(run_install "1.2.3" "1.2.3" "$release_base" "$temporary" "$malformed" 2>&1)"; then
    fail "malformed caller-supplied digest was accepted: ${malformed@Q}"
  fi
  [[ "$output" == *"archive-sha256 must be a 64-digit hexadecimal SHA-256 digest."* &&
     ! -s "$temporary/download.log" && ! -s "$temporary/version.log" &&
     ! -e "$temporary/runner/intentional" && ! -s "$temporary/github-path" ]] ||
    fail "malformed caller-supplied digest did not fail before installation: ${malformed@Q}"
done
[[ ! -e "$temporary/workspace/pwned" ]] || fail "a malformed caller-supplied digest ran a command"

printf '\ncorrupt\n' >>"$temporary/$asset"
if output="$(run_install "$default" "" "$releases/download/$version" 2>&1)"; then
  fail "corrupt download was accepted"
fi
[[ "$output" == *"Checksum verification failed for $asset."* && ! -s "$temporary/github-path" ]] ||
  fail "corrupt download did not fail at checksum verification"

echo "GitHub Action install paths and checksum verification passed offline."
