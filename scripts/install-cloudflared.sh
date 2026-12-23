#!/usr/bin/env bash
# Installs cloudflared from the release package that matches the runner architecture.
# Env: CLOUDFLARED_VERSION (release to install), RUNNER_TEMP (where the package is downloaded),
#      UNAME_M (override for tests; defaults to `uname -m`), DRY_RUN=1 or --dry-run (print the package URL, install nothing).
set -euo pipefail
version="${CLOUDFLARED_VERSION:-2026.10.3}"
# default_sha256 below are the sha256 of that release's .deb assets (GitHub release asset digest); update them with the version.
dry_run="${DRY_RUN:-0}"
[[ "${1:-}" = "--dry-run" ]] && dry_run=1

# An installed cloudflared already works on any architecture, so keep it (same as the old step).
if [[ "$dry_run" = 0 ]] && command -v cloudflared >/dev/null 2>&1; then
  echo "cloudflared is already installed: $(command -v cloudflared)"
  exit 0
fi

machine="${UNAME_M:-$(uname -m)}"
case "$machine" in
  x86_64|amd64)
    pkg=amd64
    default_sha256="297d906a8fef396ec888b51571e783d594bde280f3b44d63e8fa343ef2c4cc4e"
    ;;
  aarch64|arm64)
    pkg=arm64
    default_sha256="9382c5406c5cb64821114360550b8903c600b20052e9e82359acf343834be2b7"
    ;;
  *)
    echo "::error::unsupported runner architecture '$machine': cloudflared packages are published for x86_64 (amd64) and aarch64 (arm64) only" >&2
    exit 1
    ;;
esac

expected_sha256="${CLOUDFLARED_SHA256:-$default_sha256}"

url="https://github.com/cloudflare/cloudflared/releases/download/$version/cloudflared-linux-$pkg.deb"
if [[ "$dry_run" = 1 ]]; then
  echo "$url"
  exit 0
fi

dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
mkdir -p "$dir"
deb="$dir/cloudflared.deb"
echo "installing cloudflared $version for $machine from $url"
curl -fsSL --proto =https --proto-redir =https --retry 3 --connect-timeout 10 --max-time 120 -o "$deb" "$url"
if ! echo "$expected_sha256  $deb" | sha256sum -c - >/dev/null 2>&1; then
  echo "::error::checksum verification failed for $deb (expected $expected_sha256)" >&2
  exit 1
fi
sudo dpkg -i "$deb"
