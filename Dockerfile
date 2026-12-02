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
FROM golang:1.27.3-alpine3.24@sha256:f2c872bcee949b7be9c490efd02b48a8a2fbf947cdf533f1c58525ec9d8170fd AS builder

ARG TARGETPLATFORM
ARG TARGETARCH
RUN echo building for "$TARGETPLATFORM"

WORKDIR /workspace

# Build with exactly the toolchain in this image; fail (don't silently download)
# if go.mod ever requires a newer version, so the pinned image stays authoritative.
ENV GOTOOLCHAIN=local

# Patch the Go runtime with GC tuning knobs read from the environment at startup
# (see build/goruntime/lkgctune.go.in): LK_GC_ASSIST_MIN_KIB, LK_GC_FORCE_PERIOD_SEC,
# LK_GC_ASSIST_OFF_BELOW and LK_GC_MARK_PERCENT. With none of them set the runtime
# behaves as stock.
# `go build -a` below compiles the standard library from this GOROOT's source, so
# editing the source is enough (no toolchain rebuild). apply.sh fails if a stock
# line it anchors on is missing (e.g. after a Go upgrade), so the patch can't
# silently drop out.
COPY build/goruntime/ /tmp/goruntime/
RUN sh /tmp/goruntime/apply.sh "$(go env GOROOT)" && echo "Go runtime: $(go env GOVERSION)"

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

FROM alpine:3.24.3@sha256:c6b073f8e9e58d881f6ffba6ebf3b9ebd60b9e7d6e8337018c0e68bb5c356873

# Pull the latest security patches for base packages within the pinned Alpine
# release. The digest above is only refreshed by a Renovate PR, so without this
# an image can ship base-package CVEs that Alpine has already fixed.
# NOTE: this relies on the build starting with a cold layer cache, which is true
# today because the release workflow configures no buildx cache. If cache-from/
# cache-to is ever added, this layer needs a cache-busting ARG (as ../cloud does
# with SECURITY_REFRESH) or it will be served stale.
RUN apk upgrade --no-cache

COPY --from=builder /workspace/livekit-server /livekit-server

# Defaults for the patched runtime's GC knobs (documented in
# build/goruntime/lkgctune.go.in); override per deployment. The runtime prints
# the effective values to stderr at startup ("lkgc: ..."). LK_GC_FORCE_PERIOD_SEC
# and LK_GC_MARK_PERCENT are unset, so GCs are forced every 120 s and the mark
# workers use 25% of GOMAXPROCS, as in stock Go. LK_GC_ASSIST_OFF_BELOW only takes
# effect when GOMEMLIMIT is set.
ENV LK_GC_ASSIST_MIN_KIB=1 \
    LK_GC_ASSIST_OFF_BELOW=0.7

# Run the binary.
ENTRYPOINT ["/livekit-server"]
