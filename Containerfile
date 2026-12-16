# crypto-finder Builder based on:
# https://github.com/scanoss/crypto-finder/blob/main/Dockerfile
# Pin the multi-arch manifest list (not a single-arch child digest) so linux/arm64 builds resolve.
FROM registry.access.redhat.com/ubi9/go-toolset:1.27.5-1797913595@sha256:e4d929b06a0eb3388e3cd3ffa031f405e3c42426e1b04d3641dae07b89abd195 AS builder
USER root

# Set working directory
WORKDIR /build

# Copy go mod files first for better layer caching
COPY crypto-finder/go.mod crypto-finder/go.sum ./
RUN go mod download

# Copy source code
COPY .git .git
COPY .gitmodules .gitmodules
COPY crypto-finder crypto-finder

# Build arguments for version injection
ARG BUILD_DATE=unknown

# Build the binary with version info injected
RUN export GIT_COMMIT=$(git submodule status crypto-finder | awk '{print $1}') \
    && export CRYPTO_FINDER_VERSION=$(git config -f .gitmodules --get submodule.crypto-finder.branch | sed 's/^v//') \
    && cd crypto-finder \
    && CGO_ENABLED=1 GOOS=linux go build --tags netgo \
    -ldflags="-w -s -X github.com/scanoss/crypto-finder/internal/version.Version=${CRYPTO_FINDER_VERSION} \
    -X github.com/scanoss/crypto-finder/internal/version.GitCommit=${GIT_COMMIT} \
    -X github.com/scanoss/crypto-finder/internal/version.BuildDate=${BUILD_DATE}" \
    -o crypto-finder \
    ./cmd/crypto-finder

# Final image based on UBI 9
# Pin the multi-arch manifest list (not a single-arch child digest) so linux/arm64 builds resolve.
FROM registry.access.redhat.com/ubi9/ubi-minimal:latest@sha256:ef035740c07083958046691de352cf88de710866187d28116e9616afb55e8215 as final

ENV LANG="C.utf8"

COPY --from=builder /build/crypto-finder/crypto-finder /usr/local/bin/crypto-finder

RUN mkdir -p /usr/local/rules
COPY open-crypto-rules/semgrep-rules /usr/local/rules/open-crypto-rules
COPY rh-crypto-rules/semgrep-rules /usr/local/rules/rh-crypto-rules

WORKDIR /workspace

LABEL name="crypto-scanner-image" \
    summary="Tool and rules to scan sources and detect cryptographic algorithms." \
    description="Tool and rules to scan sources and detect cryptographic algorithms." \
    maintainer="exd-guild-security@redhat.com" \
    vendor="Red Hat, Inc."

ENTRYPOINT [ "crypto-finder", \
    "scan", "--no-remote-rules", \
    "--rules-dir", "/usr/local/rules/open-crypto-rules", \
    "--rules-dir", "/usr/local/rules/rh-crypto-rules", \
    "--format", "cyclonedx16", \
    "--timeout", "60m" \
]
