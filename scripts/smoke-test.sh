#!/usr/bin/env bash
# Run the built image with the hardened options from the README (read-only
# root, no capabilities, no-new-privileges, arbitrary non-root UID, empty
# /config) and wait for Sonarr's /ping to answer. Then write a runtime
# report: what runs and as whom, what listens, what has elevated rights.
# Usage: smoke-test.sh <image>
set -euo pipefail

image="$1"
name="sonarr-smoke"
report="runtime-report.md"
uid=1000
gid=1000

config="$(mktemp -d)"
sudo chown "${uid}:${gid}" "$config"
sudo chmod 0750 "$config"

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  sudo rm -rf "$config"
}
trap cleanup EXIT

docker rm -f "$name" >/dev/null 2>&1 || true
docker run -d --name "$name" \
  --read-only \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --user "${uid}:${gid}" \
  --tmpfs /tmp \
  -v "${config}:/config" \
  -p 127.0.0.1:18989:8989 \
  "$image" >/dev/null

deadline=$((SECONDS + 180))
code=""
until code="$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:18989/ping)" && [ "$code" = 200 ]; do
  if ! docker inspect -f '{{.State.Running}}' "$name" | grep -q true; then
    echo "container exited" >&2; docker logs --tail 200 "$name" >&2; exit 1
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "/ping did not return 200 within 3 minutes (last HTTP code: ${code:-none})" >&2
    docker logs --tail 200 "$name" >&2
    exit 1
  fi
  sleep 3
done
elapsed="$SECONDS"
echo "/ping answered HTTP 200 after ${elapsed}s"

# The container's own healthcheck must also pass.
health=""
for _ in $(seq 1 20); do
  docker exec "$name" wget -q --spider http://127.0.0.1:8989/ping && { health=ok; break; }
  sleep 3
done

x() { docker exec "$name" sh -c "$1" 2>/dev/null || true; }
size_bytes="$(docker image inspect --format '{{.Size}}' "$image")"
setuid="$(x "find / -xdev -perm /6000 -type f 2>/dev/null")"
setuid_count="$(printf '%s' "$setuid" | grep -c . || true)"
procs="$(x "ps -o user,pid,args")"
sockets="$(x "netstat -lnt 2>/dev/null; netstat -lnu 2>/dev/null")"
errors="$(docker logs "$name" 2>&1 | grep -E '\|(Error|Fatal)\|' | head -40 || true)"

{
  echo "### Runtime report ($(docker exec "$name" uname -m))"
  echo
  echo "- run as: \`--user ${uid}:${gid} --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp\`"
  echo "- \`/ping\`: HTTP 200 after ${elapsed}s; in-container healthcheck: ${health:-FAILED}"
  echo "- process identity: \`$(x 'id')\`"
  echo "- setuid / setgid files: ${setuid_count}"
  echo "- image size (uncompressed): $((size_bytes / 1024 / 1024)) MiB"
  echo
  echo "<details><summary>Running processes</summary>"; echo; echo '```'; echo "$procs"; echo '```'; echo "</details>"
  echo "<details><summary>Listening sockets</summary>"; echo; echo '```'; echo "$sockets"; echo '```'; echo "</details>"
  echo "<details><summary>setuid / setgid files</summary>"; echo; echo '```'; echo "${setuid:-none}"; echo '```'; echo "</details>"
  echo "<details><summary>Capabilities of PID 1</summary>"; echo; echo '```'
  x "grep -E 'Cap(Inh|Prm|Eff|Bnd|Amb)|NoNewPrivs' /proc/1/status"
  echo '```'; echo "</details>"
  echo "<details><summary>Installed packages</summary>"; echo; echo '```'
  x "apk info -v 2>/dev/null | sort"
  echo '```'; echo "</details>"
  echo "<details><summary>Disk use</summary>"; echo; echo '```'
  x "du -sh /app/sonarr /usr /lib /etc 2>/dev/null"
  echo '```'; echo "</details>"
  echo "<details><summary>Errors in the Sonarr log</summary>"; echo; echo '```'; echo "${errors:-none}"; echo '```'; echo "</details>"
} > "$report"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$report" >> "$GITHUB_STEP_SUMMARY"; fi
cat "$report"

[ "$health" = ok ] || { echo "in-container healthcheck failed" >&2; exit 1; }
