# syntax=docker/dockerfile:1
# Builds Retroglow for Linux and packs it as a .deb, an .rpm and an Arch package.
# scripts/linux-packages.sh runs it, with the repository root as the build context
# (Dockerfile.dockerignore says how little of it is sent). scripts/linux-window.sh uses its
# `qt` stage to build and test the window while working on it.

# The engine. AlmaLinux 8 has glibc 2.28, from 2018. A binary built against it runs on that
# and every later one.
FROM almalinux:8 AS engine
ARG RUST_TOOLCHAIN
RUN dnf install -y gcc && dnf clean all
RUN curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
    | sh -s -- -y --profile minimal --default-toolchain "$RUST_TOOLCHAIN"
ENV PATH=/root/.cargo/bin:$PATH
WORKDIR /src
COPY engine/Cargo.toml engine/Cargo.lock ./
COPY engine/src src
# Only the downloaded crates are kept between builds. A kept target directory would hand
# back a binary linked on whatever image built it last.
RUN --mount=type=cache,target=/root/.cargo/registry,sharing=locked \
    cargo build --release --locked && cp target/release/retroglow-engine /retroglow-engine

# What the window is built with. Ubuntu 22.04 has Qt 6.2, the oldest Qt 6 that distributions
# still in use carry, and a window built against it runs with that and every later Qt 6.
FROM ubuntu:22.04 AS qt
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates cmake g++ ninja-build qt6-base-dev libgl-dev \
    && rm -rf /var/lib/apt/lists/*

FROM qt AS window
WORKDIR /src
# The version is read from the engine's manifest, and the tests read the lines.
COPY engine/Cargo.toml engine/Cargo.toml
COPY docs/engine-lines.txt docs/engine-lines.txt
COPY linux linux
RUN cmake -S linux -B /build -G Ninja \
    && cmake --build /build \
    && ctest --test-dir /build --output-on-failure \
    && cp /build/retroglow /retroglow

FROM debian:trixie-slim AS pack
ARG TARGETARCH
RUN apt-get update \
    && apt-get install -y --no-install-recommends binutils ca-certificates curl desktop-file-utils \
    && rm -rf /var/lib/apt/lists/*

# A pinned release, checked against its SHA-256.
ARG NFPM_VERSION=2.49.2
ARG NFPM_SHA256_AMD64=494554fc9105c0bcea5c5e8e6cb9b4ac155ff5b22f27501c9e9e8d8803ca1c15
ARG NFPM_SHA256_ARM64=c8fbda66464c76d0dff238ac6edbca5d818c14b333a10611f7dd9a492b7cefde
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) nfpm_arch=x86_64 nfpm_sha=$NFPM_SHA256_AMD64 ;; \
      arm64) nfpm_arch=arm64 nfpm_sha=$NFPM_SHA256_ARM64 ;; \
      *) echo "No packages are built for $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    cd /opt; \
    curl -fsSL -o nfpm.tar.gz "https://github.com/goreleaser/nfpm/releases/download/v${NFPM_VERSION}/nfpm_${NFPM_VERSION}_Linux_${nfpm_arch}.tar.gz"; \
    printf '%s  %s\n' "$nfpm_sha" nfpm.tar.gz | sha256sum --check --strict; \
    tar -xzf nfpm.tar.gz -C /usr/local/bin nfpm; \
    rm nfpm.tar.gz

WORKDIR /repo
COPY LICENSE ./
COPY packaging/linux packaging/linux
COPY --from=engine /retroglow-engine /retroglow-engine
COPY --from=window /retroglow /retroglow
ARG VERSION
RUN packaging/linux/pack.sh /retroglow /retroglow-engine "$VERSION" /out

# What `docker build --output` copies out: the packages and nothing else.
FROM scratch
COPY --from=pack /out/ /
