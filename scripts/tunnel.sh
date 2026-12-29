#!/usr/bin/env bash
# Starts (or restarts) a Cloudflare quick tunnel to ORIGIN and writes its public URL to $LP_DIR/url.
# Env: ORIGIN (default http://127.0.0.1:8080), HOST_HEADER (optional), HEALTH_PATH (default /), LP_DIR.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
origin="${ORIGIN:-http://127.0.0.1:8080}"
health="${HEALTH_PATH:-/}"
dir="${LP_DIR:?LP_DIR is required}"
mkdir -p "$dir"
pkill -x cloudflared 2>/dev/null || true
sleep 1
: > "$dir/tunnel.log"
args=(tunnel --no-autoupdate --url "$origin")
[[ -n "${HOST_HEADER:-}" ]] && args+=(--http-host-header "$HOST_HEADER")
setsid nohup cloudflared "${args[@]}" > "$dir/tunnel.log" 2>&1 < /dev/null &
url=""
for _ in $(seq 60); do
  url=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$dir/tunnel.log" |
    grep -vxF 'https://api.trycloudflare.com' | head -1 || true)
  [[ -n "$url" ]] && break
  api_error=$(grep -F 'https://api.trycloudflare.com/tunnel' "$dir/tunnel.log" |
    grep -im1 -E 'error|err |rate.?limit|429' || true)
  if [[ -n "$api_error" ]]; then
    echo "::error::cloudflared could not create a quick tunnel"
    printf '%s\n' "$api_error"
    exit 1
  fi
  sleep 2
done
[[ -n "$url" ]] || { echo "::error::no tunnel URL"; tail -20 "$dir/tunnel.log"; exit 1; }
echo "$url" > "$dir/url"
# A fresh quick-tunnel name usually answers within 20 seconds, but Cloudflare sometimes publishes it only 5 to 20 minutes
# later (github.com/cloudflare/cloudflared/issues/1835). A new tunnel would start that wait again, so stay with this one for
# 12 minutes. The clock counts, not the number of tries: one try can take 10 seconds.
wait_s="${TUNNEL_WAIT:-720}"; warn_s="${TUNNEL_WARN:-120}"; began=$SECONDS; warned=""
while (( SECONDS - began < wait_s )); do
  if [[ -z "$warned" ]] && (( SECONDS - began >= warn_s )); then
    warned=1; echo "::warning::$url has no address yet; waiting for up to $((wait_s / 60)) minutes"
  fi
  bash "$here/reach.sh" "$url$health" && { echo "tunnel up: $url"; exit 0; }
  sleep 3
done
echo "::error::the tunnel $url did not answer $health in time"
host="${url#https://}"
echo "last answer: $(curl --proto '=https' -sS -m 10 -o /dev/null -w '%{http_code}' "$url$health" 2>&1 || true)"
echo "this machine resolves it to: $(getent ahosts "$host" | awk '{print $1}' | sort -u | tr '\n' ' ')"
echo "1.1.1.1 resolves it to: $(curl --proto '=https' -fsS -m 10 -H 'accept: application/dns-json' "https://1.1.1.1/dns-query?name=$host&type=A" 2>&1 || true)"
echo "with that DNS it answers: $(curl --proto '=https' -sS -m 10 --doh-url https://1.1.1.1/dns-query -o /dev/null -w '%{http_code}' "$url$health" 2>&1 || true)"
tail -40 "$dir/tunnel.log"
exit 1
