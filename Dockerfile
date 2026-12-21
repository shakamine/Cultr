ARG ROCKER_IMAGE=docker.io/rocker/r-ver:4.6.2
ARG ROCKER_DIGEST=sha256:bb60d7b0725fd528a847fc8d5193c8c6c215e7b453cd6d5440627d6ee21984a4
FROM ${ROCKER_IMAGE}@${ROCKER_DIGEST} AS base
ENV CULTR_LIBRARY=/opt/cultr-library
WORKDIR /opt/cultr

FROM base AS packages
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    cmake curl libcurl4-openssl-dev pkg-config zlib1g-dev
COPY renv.lock ./
COPY scripts/library.R scripts/setup.R ./scripts/
# Link fs to its bundled libuv and avoid links to the builder's renv cache.
RUN USE_BUNDLED_LIBUV=1 RENV_CONFIG_CACHE_ENABLED=FALSE MAKEFLAGS=-j2 \
    Rscript --vanilla scripts/setup.R \
    && chmod -R a+rX "$CULTR_LIBRARY"

# Preserve third-party notices omitted by R CMD INSTALL. Use the exact build inputs.
RUN set -eu; cd /root/.cache/R/renv/source/repository; mkdir /notices; \
    for pkg in bslib cli fastmap later rlang shiny vctrs; do \
        tar -xzf "$pkg"/*.tar.gz -C /notices "$pkg/LICENSE.note"; \
    done; \
    tar -xzf httpuv/*.tar.gz -C /notices httpuv/src/libuv/LICENSE httpuv/src/http-parser/LICENSE-MIT; \
    tar -xzf sass/*.tar.gz -C /notices sass/src/libsass/COPYING sass/src/libsass/LICENSE; \
    tar -xOzf fs/*.tar.gz --wildcards 'fs/tools/libuv-*.tar.gz' | \
        tar -xzf - -C /notices --wildcards 'libuv-*/LICENSE' 'libuv-*/LICENSE-extra'

FROM base
RUN useradd --create-home --user-group --uid 10001 cultr \
    && install -d -m 0700 -o cultr -g cultr /data
COPY --from=packages /opt/cultr-library /opt/cultr-library
COPY --from=packages /notices/ /usr/share/doc/cultr/
COPY docker/ /usr/share/doc/cultr/
COPY LICENSE app.R renv.lock ./
COPY scripts/library.R scripts/run.R scripts/upgrade-db.R scripts/check-db.R ./scripts/
COPY src/ ./src/
# Local checkouts can have restrictive permissions or writable Windows mounts.
RUN chmod -R a+rX,go-w /opt/cultr /usr/share/doc/cultr

# A source checkout has no release identity. Never inherit Rocker's release
# metadata or apply any one component's license to the entire image.
ARG ROCKER_IMAGE
ARG ROCKER_DIGEST
ARG CULTR_VERSION=local
ARG CULTR_REVISION
ARG CULTR_CREATED
RUN test "$CULTR_VERSION" = local || \
    tr -d '\r' < src/transport.R | grep -Fxq "cultr_version <- \"$CULTR_VERSION\""
LABEL org.opencontainers.image.title="Cultr" \
      org.opencontainers.image.description="A cell culture logbook and planner built with R Shiny and SQLite" \
      org.opencontainers.image.source="https://github.com/shakamine/Cultr" \
      org.opencontainers.image.authors="Shoshin Akamine" \
      org.opencontainers.image.vendor="Cultr" \
      org.opencontainers.image.version="$CULTR_VERSION" \
      org.opencontainers.image.revision="$CULTR_REVISION" \
      org.opencontainers.image.created="$CULTR_CREATED" \
      org.opencontainers.image.licenses="" \
      org.opencontainers.image.base.name="$ROCKER_IMAGE" \
      org.opencontainers.image.base.digest="$ROCKER_DIGEST"

ENV CULTR_DB=/data/cultr.sqlite CULTR_HOST=0.0.0.0
USER cultr
EXPOSE 4317
# Let Shiny unwind its shutdown handlers on a normal container stop.
STOPSIGNAL SIGINT
CMD ["Rscript", "--vanilla", "scripts/run.R"]
