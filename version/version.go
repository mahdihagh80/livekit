// Copyright 2023 LiveKit, Inc.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package version

const Version = "1.13.11"

// GoRuntimePatch names the Go runtime patch the binary was built with, or is
// empty for a stock runtime. The Dockerfile applies build/goruntime (the LK_GC_*
// GC knobs) and sets this to "lkgc" with -ldflags -X. A stock runtime ignores
// the LK_GC_* environment variables.
var GoRuntimePatch = ""
