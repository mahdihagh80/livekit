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

// GCOverAssistKiB is the Go runtime's minimum GC mark-assist work
// (runtime.gcOverAssistWork) in KiB. The stock runtime uses 64; the Dockerfile
// patches the runtime source and sets this with -ldflags -X so a running server
// reports which runtime it was built with.
var GCOverAssistKiB = "64"
