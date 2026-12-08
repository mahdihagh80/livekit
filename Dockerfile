# Copyright 2023 LiveKit, Inc.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# Pinned by digest so the build is reproducible even if the tag is republished.
# The tag is kept alongside it for readability; Renovate updates both together.
# This image is also the single source of truth for the Go toolchain: CI reads the
# version out of this line (see .github/scripts/go-version.sh) so tests and images
# always run the same runtime.
FROM golang:1.27.4-alpine3.24@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS builder

ARG TARGETPLATFORM
ARG TARGETARCH
RUN echo building for "$TARGETPLATFORM"

WORKDIR /workspace

# Build with exactly the toolchain in this image; fail (don't silently download)
# if go.mod ever requires a newer version, so the pinned image stays authoritative.
ENV GOTOOLCHAIN=local

# Replace the image's Go toolchain with one built from our fork of Go
# (github.com/mahdihagh80/go, branch lk-go1.27.4), which changes the runtime's GC:
# - tuning knobs read from the environment at startup (src/runtime/lkgctune.go in
#   the fork): LK_GC_ASSIST_MIN_KIB, LK_GC_FORCE_PERIOD_SEC, LK_GC_ASSIST_OFF_BELOW
#   and LK_GC_MARK_PERCENT. With none of them set those behave as stock.
# - the central sudog free list is cleared before the GC's stop-the-world pause
#   instead of during it (src/runtime/lkgcpause.go in the fork). Always on.
# The fork is based on the same Go release as the FROM line above, so CI (which
# reads the Go version from that line) tests on the release the fork is built on.
# The image's own toolchain only bootstraps the fork's. The fork is pinned by
# commit; LK_GO_VERSION is that commit's VERSION and the build fails if the
# toolchain reports anything else. To move to a new Go release, rebase the fork
# onto the release tag, bump its VERSION, and update the FROM line above and the
# two values here together.
ARG LK_GO_REPO=https://github.com/mahdihagh80/go.git
# tag go1.27.4-lk1
ARG LK_GO_COMMIT=30257028e05836740c2dc11a5eac8e54af554109
ARG LK_GO_VERSION=go1.27.4-lk1
RUN apk add --no-cache bash git \
    && git init -q /usr/local/lkgo && cd /usr/local/lkgo \
    && git fetch -q --depth 1 "$LK_GO_REPO" "$LK_GO_COMMIT" && git checkout -q FETCH_HEAD \
    && rm -rf .git \
    && (cd src && GOROOT_BOOTSTRAP=/usr/local/go CGO_ENABLED=0 ./make.bash) \
    && rm -rf /usr/local/go && mv /usr/local/lkgo /usr/local/go \
    && test "$(go env GOVERSION)" = "$LK_GO_VERSION" \
    && echo "Go toolchain: $(go env GOVERSION)"

# Copy the Go Modules manifests
COPY go.mod go.mod
COPY go.sum go.sum
# cache deps before building and copying source so that we don't need to re-download as much
# and so that source changes don't invalidate our downloaded layer
RUN go mod download

# Copy the go source
COPY cmd/ cmd/
COPY pkg/ pkg/
COPY test/ test/
COPY version/ version/

RUN CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GO111MODULE=on go build -a \
    -ldflags "-X github.com/livekit/livekit-server/version.GoRuntimePatch=lkgc" \
    -o livekit-server ./cmd/server

FROM alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

# Pull the latest security patches for base packages within the pinned Alpine
# release. The digest above is only refreshed by a Renovate PR, so without this
# an image can ship base-package CVEs that Alpine has already fixed.
# NOTE: this relies on the build starting with a cold layer cache, which is true
# today because the release workflow configures no buildx cache. If cache-from/
# cache-to is ever added, this layer needs a cache-busting ARG (as ../cloud does
# with SECURITY_REFRESH) or it will be served stale.
RUN apk upgrade --no-cache

COPY --from=builder /workspace/livekit-server /livekit-server

# Defaults for the fork's GC knobs (documented in src/runtime/lkgctune.go in the
# fork); override per deployment. The runtime prints the effective values to
# stderr at startup ("lkgc: ..."). LK_GC_FORCE_PERIOD_SEC and LK_GC_MARK_PERCENT
# are unset, so GCs are forced every 120 s and the mark workers use 25% of
# GOMAXPROCS, as in stock Go. LK_GC_ASSIST_OFF_BELOW only takes effect when
# GOMEMLIMIT is set.
ENV LK_GC_ASSIST_MIN_KIB=1 \
    LK_GC_ASSIST_OFF_BELOW=0.7

# Run the binary.
ENTRYPOINT ["/livekit-server"]
