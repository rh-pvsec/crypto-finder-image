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
COPY crypto-finder .

# Build arguments for version injection
ARG VERSION=dev
ARG GIT_COMMIT=unknown
ARG BUILD_DATE=unknown

# Build the binary with version info injected
RUN CGO_ENABLED=1 GOOS=linux go build --tags netgo \
    -ldflags="-w -s -X github.com/scanoss/crypto-finder/internal/version.Version=${VERSION} \
    -X github.com/scanoss/crypto-finder/internal/version.GitCommit=${GIT_COMMIT} \
    -X github.com/scanoss/crypto-finder/internal/version.BuildDate=${BUILD_DATE}" \
    -o crypto-finder \
    ./cmd/crypto-finder

# Final image based on UBI 9
# Pin the multi-arch manifest list (not a single-arch child digest) so linux/arm64 builds resolve.
FROM registry.access.redhat.com/ubi9/ubi-minimal:latest@sha256:66d1fdeeb28ccb47a769750494fddba2b23ddbca7dc3958f67ede3ff1d501b3d as final

# Install OpenGrep (minimum version 1.12.1)
# TODO: cosign verification of binary
COPY install-opengrep.sh /root
RUN /root/install-opengrep.sh -v v1.22.0 \
    && rm -f /root/install-opengrep.sh

# Add opengrep to PATH
ENV PATH="$PATH:/root/.opengrep/cli/latest"
ENV LANG="C.utf8"

COPY --from=builder /build/crypto-finder /usr/local/bin/crypto-finder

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
    "--format", "cyclonedx", \
    "--timeout", "60m" \
]
