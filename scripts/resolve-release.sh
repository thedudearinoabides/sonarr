#!/usr/bin/env bash
# Ask GitHub for the newest Sonarr release and print version, major version,
# and the musl download URL and SHA-256 for both architectures as GitHub
# Actions outputs. The SHA-256 is the asset digest GitHub computes for each
# release file.
set -euo pipefail

API="repos/Sonarr/Sonarr/releases/latest"

if command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
  json="$(gh api "$API")"
else
  json="$(curl -fsS --retry 5 --retry-delay 5 -H 'Accept: application/vnd.github+json' "https://api.github.com/${API}")"
fi

tag="$(jq -r '.tag_name // empty' <<<"$json")"
version="${tag#v}"

# Refuse anything unexpected before it reaches a shell, a URL or a tag.
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad version: $version" >&2; exit 1; }
[ "$(jq -r '.draft or .prerelease' <<<"$json")" = false ] || { echo "latest release is a draft or prerelease" >&2; exit 1; }

major="${version%%.*}"
prefix="https://github.com/Sonarr/Sonarr/releases/download/"

out="version=$version
major=$major"

for pair in amd64:x64 arm64:arm64; do
  arch="${pair%%:*}"
  name="Sonarr.main.${version}.linux-musl-${pair#*:}.tar.gz"
  url="$(jq -r --arg n "$name" '.assets[] | select(.name == $n) | .browser_download_url' <<<"$json")"
  digest="$(jq -r --arg n "$name" '.assets[] | select(.name == $n) | .digest // empty' <<<"$json")"
  sha256="${digest#sha256:}"

  [ "$url" = "${prefix}v${version}/${name}" ] || { echo "unexpected download URL for $arch: $url" >&2; exit 1; }
  [[ "$digest" == sha256:* ]] || { echo "no sha256 digest for $name" >&2; exit 1; }
  [[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "missing or bad sha256 for $arch: $sha256" >&2; exit 1; }

  out="$out
url_${arch}=$url
sha256_${arch}=$sha256"
done

echo "$out" | tee -a "${GITHUB_OUTPUT:-/dev/stdout}"
