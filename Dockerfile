# Sonarr on Alpine, minimal and hardened.
#
# The fetch stage downloads Sonarr's official musl build from its GitHub
# release and BuildKit checks it against the SHA-256 that GitHub publishes for
# that release asset (CI passes version, architecture and checksum as build
# args). Nothing from the download is executed at build time.
#
# The final image has only Alpine, the shared libraries Sonarr needs, and
# Sonarr itself (read-only, owned by root). It runs as a non-root user; any
# UID/GID works (--user), only /config needs to be writable.

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS fetch

ARG SONARR_VERSION
# x64 or arm64
ARG SONARR_ARCH
ARG SONARR_SHA256

ADD --checksum=sha256:${SONARR_SHA256} https://github.com/Sonarr/Sonarr/releases/download/v${SONARR_VERSION}/Sonarr.main.${SONARR_VERSION}.linux-musl-${SONARR_ARCH}.tar.gz /tmp/sonarr.tar.gz

# Removed: Sonarr.Update (the self-updater; the image is immutable), the
# Windows service helpers and debug symbols. package_info tells Sonarr it is
# managed by Docker, so the UI never tries to update itself.
RUN set -eu; \
    mkdir -p /out/app/sonarr/bin /out/config; \
    tar -xzf /tmp/sonarr.tar.gz -C /out/app/sonarr/bin --strip-components=1; \
    rm -rf /out/app/sonarr/bin/Sonarr.Update /out/app/sonarr/bin/ServiceInstall /out/app/sonarr/bin/ServiceUninstall; \
    find /out/app/sonarr/bin -name '*.pdb' -type f -delete; \
    printf 'UpdateMethod=docker\nBranch=main\nPackageVersion=%s\nPackageAuthor=[thedudearinoabides/sonarr](https://github.com/thedudearinoabides/sonarr)\n' \
      "${SONARR_VERSION}" > /out/app/sonarr/package_info; \
    chmod -R u=rwX,go=rX /out/app; \
    chmod 0755 /out/app/sonarr/bin/Sonarr; \
    chown 65532:65532 /out/config; \
    chmod 0750 /out/config

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

ARG SONARR_VERSION
ENV SONARR_VERSION=${SONARR_VERSION} \
    DOTNET_EnableDiagnostics=0 \
    DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=false \
    XDG_CONFIG_HOME=/config/xdg

COPY --from=fetch /out/ /

# Changes every CI run so the package layer is never served stale from the
# build cache and new Alpine security fixes land on every build. Packages are
# floor-pinned to the Alpine 3.24 branch versions; within a stable branch
# Alpine only ships fixes.
ARG APK_REFRESH=manual
RUN echo "apk refresh ${APK_REFRESH}" >/dev/null; \
    set -eu; \
    apk upgrade --no-cache; \
    apk add --no-cache \
      'ca-certificates>=20261020-r0' \
      icu-libs~78.1 \
      libgcc~15.2 \
      libstdc++~15.2 \
      sqlite-libs~3.53 \
      'tzdata>=2026f-r0'; \
    rm -rf /var/cache/apk/* /usr/share/man /usr/share/doc

USER 65532:65532
EXPOSE 8989
VOLUME ["/config"]

HEALTHCHECK --interval=60s --timeout=10s --start-period=2m --retries=3 \
  CMD ["wget", "-q", "--spider", "http://127.0.0.1:8989/ping"]

ENTRYPOINT ["/app/sonarr/bin/Sonarr", "-nobrowser", "-data=/config"]
