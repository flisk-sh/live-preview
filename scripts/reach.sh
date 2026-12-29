#!/usr/bin/env bash
# Is the preview up for a visitor? Usage: reach.sh <url> [seconds]
# The runner's own DNS can go on saying "no such name" long after Cloudflare has published it, because it was asked too
# early and remembers the answer. So a link that the runner cannot find is tried once more with the DNS of 1.1.1.1.
set -euo pipefail
url="${1:?url}" max="${2:-10}"
curl --proto '=https' -fsS -m "$max" -o /dev/null "$url" 2>/dev/null ||
  curl --proto '=https' -fsS -m "$max" --doh-url https://1.1.1.1/dns-query -o /dev/null "$url" 2>/dev/null
