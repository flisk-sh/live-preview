#!/usr/bin/env bash
# Exercise polling with synthetic logs. No network, tunnel or process killing.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture/bin"

printf '#!/usr/bin/env bash\nexit 0\n' > "$fixture/bin/pkill"
printf '#!/usr/bin/env bash\ncat "$TUNNEL_TEST_LOG"\n' > "$fixture/bin/setsid"
cat > "$fixture/bin/sleep" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$1" >> "$LP_DIR/sleeps"
/bin/sleep 0.02
EOF
cat > "$fixture/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${@: -1}" >> "$LP_DIR/requests"
[ "$(wc -l < "$LP_DIR/requests")" -gt "${SILENT_PROBES:-0}" ]
EOF
chmod +x "$fixture/bin/"*
export PATH="$fixture/bin:$PATH"
export ORIGIN='http://127.0.0.1:8080' HEALTH_PATH='/' HOST_HEADER=''

export LP_DIR="$fixture/rate-limited"
export TUNNEL_TEST_LOG="$fixture/error.log"
printf '%s\n' 'ERR Failed to request quick tunnel error="429 from https://api.trycloudflare.com/tunnel"' > "$TUNNEL_TEST_LOG"
status=0
output=$(bash "$here/tunnel.sh" 2>&1) || status=$?
test "$status" -eq 1
test ! -e "$LP_DIR/url"
test ! -e "$LP_DIR/requests"
test "$(wc -l < "$LP_DIR/sleeps")" -lt 10
grep -Fq '429 from https://api.trycloudflare.com/tunnel' <<< "$output"

export LP_DIR="$fixture/success"
export TUNNEL_TEST_LOG="$fixture/ready.log"
url='https://word-word-word-word.trycloudflare.com'
printf '%s\n' "INF |  $url  |" > "$TUNNEL_TEST_LOG"
bash "$here/tunnel.sh"
test "$(cat "$LP_DIR/url")" = "$url"
test "$(cat "$LP_DIR/requests")" = "$url/"

# Cloudflare can publish the name minutes late: the same tunnel must still be used then, not given up.
export LP_DIR="$fixture/late"
# Each try asks twice, so 150 silent requests are 75 tries.
SILENT_PROBES=150 bash "$here/tunnel.sh"
test "$(cat "$LP_DIR/url")" = "$url"
test "$(wc -l < "$LP_DIR/requests")" -eq 151

# The wait and the warning follow the clock, however long one try takes.
export LP_DIR="$fixture/never"
status=0
output=$(TUNNEL_WAIT=2 TUNNEL_WARN=1 SILENT_PROBES=100000 bash "$here/tunnel.sh" 2>&1) || status=$?
test "$status" -eq 1
test "$(grep -c 'has no address yet' <<< "$output")" -eq 1
grep -Fq "did not answer / in time" <<< "$output"
echo 'All tunnel cases passed'
