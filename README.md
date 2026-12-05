# Sonarr, hardened and minimal

A small multi-arch (linux/amd64, linux/arm64) container image of
[Sonarr](https://sonarr.tv) on Alpine Linux, built on native runners (no
emulation) from Sonarr's official release, vulnerability-scanned, signed, and
published to GHCR as `ghcr.io/thedudearinoabides/sonarr`.

This is an independent build. It is not affiliated with or supported by the
Sonarr project.

What makes it different from most Sonarr images:

- runs as a non-root user by default (UID/GID 65532) and with any UID/GID you
  pass with `--user`; there is no init script, no `PUID`/`PGID`, no `chown`
  at start, and nothing that needs root;
- works with a read-only root filesystem, all capabilities dropped and
  `no-new-privileges`; only `/config` (and a `/tmp` tmpfs) are written to;
- contains Alpine, the few libraries Sonarr needs (ICU, SQLite, CA
  certificates, time zone data, the C++ runtime) and Sonarr itself, nothing
  else;
- Sonarr's built-in updater is removed and the UI is told the install is
  managed by Docker, so the image never changes itself.

## How the image is made

The [build workflow](.github/workflows/build.yaml), which calls the shared
[container-ci](https://github.com/thedudearinoabides/container-ci) pipeline, runs on every push and
pull request, daily, and on demand:

1. Asks GitHub for the newest `Sonarr/Sonarr` release and reads the SHA-256
   digest GitHub publishes for each musl release archive. Version, URL and
   checksum are validated before use.
2. Builds the [Dockerfile](Dockerfile): the archive is downloaded inside the
   build and BuildKit refuses it unless it matches that SHA-256. The base is
   `alpine` pinned by digest, with every pending Alpine update applied.
3. **Fails the run if Trivy finds any fixable vulnerability rated MEDIUM or
   higher outside Sonarr's own files.** Sonarr's files (listed in
   [.trivy-vendor-paths](.trivy-vendor-paths)) only change with a new Sonarr
   release, so they do not block the build; they are still scanned, and every
   finding goes to the run summary, the Security tab and the report artifact.
4. Runs the image exactly as shown under [Run](#run) (read-only, no
   capabilities, arbitrary UID, empty `/config`) and waits for `/ping`, then
   records a runtime report: processes and their user, listening sockets,
   setuid files, image size.
5. On `main` only, in a protected environment: pushes each architecture by
   digest with an SPDX SBOM attestation and a signed vulnerability
   attestation, then creates the multi-arch manifest, tags it, and signs it
   with Sigstore (keyless, tied to this repository's workflow).

Each architecture builds on its own native GitHub runner (`ubuntu-24.04` and
`ubuntu-24.04-arm`). A failed run never touches the tags already published.
On the daily schedule, if the newest Sonarr version is already published, the
published image is rescanned with the latest vulnerability data instead of
being rebuilt.

## Tags

| Tag | Meaning |
|---|---|
| `latest` | newest Sonarr release |
| `<major>` e.g. `4` | newest release in that major version |
| `<version>` e.g. `4.0.20.3014` | that Sonarr release, rebuilt with Alpine updates |
| `<version>-<yyyymmdd>` | immutable build of that day, for pinning and rollback |

## Verify before running

The image signature:

```sh
cosign verify ghcr.io/thedudearinoabides/sonarr:latest \
  --certificate-identity-regexp '^https://github\.com/thedudearinoabides/container-ci/\.github/workflows/image\.yaml@' \
  --certificate-github-workflow-repository thedudearinoabides/sonarr \
  --certificate-github-workflow-ref refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

The SBOM attestation (per architecture image), with the GitHub CLI:

```sh
gh attestation verify oci://ghcr.io/thedudearinoabides/sonarr:latest \
  --owner thedudearinoabides --predicate-type https://spdx.dev/Document/v2.3
```

## Known vulnerabilities

Every image is scanned in full, including Sonarr's own files, and the results
are published so you can decide for yourself:

- each run's summary has a table of findings by severity, split into Sonarr's
  files and everything else;
- the repository's **Security** tab lists every finding;
- every published image carries a signed vulnerability attestation:

  ```sh
  cosign verify-attestation --type vuln \
    --certificate-identity-regexp '^https://github\.com/thedudearinoabides/container-ci/\.github/workflows/image\.yaml@' \
    --certificate-github-workflow-repository thedudearinoabides/sonarr \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    ghcr.io/thedudearinoabides/sonarr:latest | jq -r .payload | base64 -d | jq .predicate
  ```

Findings in Sonarr's files (for example the .NET runtime or libraries bundled
in the release) can only be fixed by a new Sonarr release, so they are
reported but do not block a build. Fixable findings anywhere else do.

## Run

```sh
docker run -d --name sonarr \
  --user 99:100 \
  --read-only \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --tmpfs /tmp \
  -p 8989:8989 \
  -e TZ=America/New_York \
  -v /path/to/sonarr/config:/config \
  -v /path/to/data:/data \
  -v /path/to/downloads:/downloads \
  -v /path/to/shows:/shows \
  --restart unless-stopped \
  ghcr.io/thedudearinoabides/sonarr:latest
```

The `/config` directory on the host must be writable by the UID/GID given
with `--user`; the media and download directories need whatever access you
want Sonarr to have. `/data`, `/downloads` and `/shows` are only examples;
mount your media wherever you like and point Sonarr at it.

The same with Compose:

```yaml
services:
  sonarr:
    image: ghcr.io/thedudearinoabides/sonarr:latest
    user: "99:100"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    tmpfs: [/tmp]
    ports: ["8989:8989"]
    environment:
      TZ: America/New_York
    volumes:
      - /path/to/sonarr/config:/config
      - /path/to/data:/data
      - /path/to/downloads:/downloads
      - /path/to/shows:/shows
    restart: unless-stopped
```

The image has a healthcheck on `http://127.0.0.1:8989/ping`.

### Moving from another Sonarr image

Copy the old config directory (the one with `config.xml` and
`sonarr.db`) to the new `/config` and give it to the UID/GID you run with,
for example `chown -R 99:100 /path/to/sonarr/config`. Sonarr's built-in
updates are disabled; update by pulling a newer tag.
