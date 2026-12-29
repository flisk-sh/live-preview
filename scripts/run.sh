#!/usr/bin/env bash
# Opens the tunnel, prints the link, then keeps the run alive for MINUTES while watching it:
# every 30 s the public link (and HEALTH_CMD, if set) is checked; after 3 failures in a row the tunnel is restarted
# (the URL changes, up to 5 times). With PG_CONTAINER set the database is saved every 2 minutes and on exit.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
export LP_DIR="${LP_DIR:-$RUNNER_TEMP/live-preview}"
mkdir -p "$LP_DIR"
minutes="${MINUTES:-60}"

save() { [ -n "${PG_CONTAINER:-}" ] && [ -n "${STATE_KEY:-}" ] && bash "$here/state.sh" save || true; }
trap 'save' EXIT
last_save=0
save_when_due() { if [[ $(( $(date +%s) - last_save )) -ge 120 ]]; then save; last_save=$(date +%s); fi; }
# A new name can take 12 minutes. The preview still ends on time and the database is still saved while that runs.
restart_tunnel() {
  bash "$here/tunnel.sh" & local pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [[ "$(date +%s)" -ge "$until_s" ]]; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1; fi
    save_when_due
    sleep 5
  done
  wait "$pid"
}

# tunnel.sh waits long for a slow name. If that one never answers, a second tunnel with another name gets the same time.
bash "$here/tunnel.sh" || { echo "::warning::the first tunnel did not come up; trying another"; bash "$here/tunnel.sh" || exit 1; }
until_s=$(( $(date +%s) + minutes * 60 ))
url=$(cat "$LP_DIR/url")
echo "url=$url" >> "${GITHUB_OUTPUT:-/dev/null}"
{
  echo "### Live preview"
  echo "- Link: $url"
  echo "- Stays up for $minutes minutes (the link is new on every run)"
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
echo "LIVE PREVIEW: $url"
# An annotation is readable through the API while the job runs; the log and the summary are only available after it ends.
echo "::notice title=Live preview link::$url"
# The commit status is readable through the API at once, while the job is still running. Needs "statuses: write" on the job.
publish_status() {
  [ -n "${GH_TOKEN:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] && [ -n "${GITHUB_SHA:-}" ] || return 0
  curl --proto '=https' -fsS -m 15 -X POST -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" \
    "${GITHUB_API_URL:-https://api.github.com}/repos/$GITHUB_REPOSITORY/statuses/$GITHUB_SHA" \
    -d "{\"state\":\"success\",\"context\":\"live-preview\",\"description\":\"Live link, up for $minutes minutes\",\"target_url\":\"$1\"}" >/dev/null 2>&1 || echo "::warning::could not publish the link as a commit status (needs statuses: write)"
}
publish_status "$url"

fails=0; restarts=0
while [[ "$(date +%s)" -lt "$until_s" ]]; do
  url=$(cat "$LP_DIR/url"); ok=1
  curl --proto '=https' -fsS -m 15 -o /dev/null "$url${HEALTH_PATH:-/}" 2>/dev/null || ok=0
  [[ -n "${HEALTH_CMD:-}" ]] && { bash -c "$HEALTH_CMD" >/dev/null 2>&1 || ok=0; }
  if [[ "$ok" = 1 ]]; then fails=0; else fails=$((fails + 1)); echo "::warning::check failed ($fails in a row) for $url"; fi
  if [[ "$fails" -ge 3 ]]; then
    [[ "$restarts" -ge 5 ]] && { echo "::error::the tunnel failed 5 times; giving up"; exit 1; }
    restarts=$((restarts + 1)); echo "::warning::restarting the tunnel ($restarts); the link changes"
    if restart_tunnel; then fails=0; echo "NEW LINK: $(cat "$LP_DIR/url")"; publish_status "$(cat "$LP_DIR/url")"; echo "::notice title=Live preview link (restart $restarts)::$(cat "$LP_DIR/url")"; echo "- Link after restart $restarts: $(cat "$LP_DIR/url")" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"; fi
  fi
  save_when_due
  sleep 30
done
echo "the end time passed after $restarts tunnel restart(s)"
