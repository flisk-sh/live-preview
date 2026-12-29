#!/usr/bin/env bash
# A link that only the runner's own DNS does not know is up; a link that nobody knows is not. No network needed.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture/bin"
cat > "$fixture/bin/curl" <<'SH'
#!/usr/bin/env bash
[[ "${@: -1}" = https://word.trycloudflare.com/ ]] || exit 3
case "$KNOWN_TO" in
  everyone) exit 0 ;;
  public) [[ " $* " = *" --doh-url https://1.1.1.1/dns-query "* ]] || exit 6 ;;
  nobody) exit 6 ;;
esac
SH
cat > "$fixture/bin/setsid" <<'SH'
#!/usr/bin/env bash
echo 'INF | https://word.trycloudflare.com |'
SH
printf '#!/usr/bin/env bash\nexit 0\n' > "$fixture/bin/pkill"
printf '#!/usr/bin/env bash\n/bin/sleep 0.02\n' > "$fixture/bin/sleep"
chmod +x "$fixture/bin/"*
export PATH="$fixture/bin:$PATH" LP_DIR="$fixture/lp" HEALTH_PATH=/

url=https://word.trycloudflare.com/
KNOWN_TO=everyone bash "$here/reach.sh" "$url"
KNOWN_TO=public bash "$here/reach.sh" "$url"
if KNOWN_TO=nobody bash "$here/reach.sh" "$url"; then echo "a link that nobody knows must not count as up" >&2; exit 1; fi

# The tunnel is kept, not given up, when only the runner's DNS is behind.
output=$(KNOWN_TO=public TUNNEL_WAIT=2 bash "$here/tunnel.sh")
grep -Fq "tunnel up: https://word.trycloudflare.com" <<< "$output"
echo 'A link counts as up when a visitor can open it'
