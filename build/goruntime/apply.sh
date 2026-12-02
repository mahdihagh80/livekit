#!/bin/sh
# Copyright 2026 LiveKit, Inc.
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

# Applies the LiveKit GC tuning patch to a Go runtime source tree:
#   usage: apply.sh GOROOT
#
# It adds lkgctune.go (the LK_GC_* env knobs, documented there) and makes five
# anchored edits to stock runtime files. Each anchor must match exactly once, or
# the script fails, so a Go upgrade can't silently drop or misplace the patch.
# Afterwards `go build -a` compiles the standard library from the patched source;
# no toolchain rebuild is needed.
#
# Runs under busybox sh/awk (golang alpine image); needs no patch or git.
set -eu

goroot=${1:?usage: apply.sh GOROOT}
here=$(cd "$(dirname "$0")" && pwd)
rt="$goroot/src/runtime"

die() { echo "apply.sh: $*" >&2; exit 1; }

# edit FILE MODE ANCHOR TEXT
#   Replace (MODE=replace), or insert TEXT after (after) or before (before), the
#   one line of FILE equal to ANCHOR. TEXT may hold several lines; "before" adds
#   a blank line between TEXT and ANCHOR.
edit() {
	f="$rt/$1"; mode=$2; anchor=$3; text=$4
	n=$(awk -v a="$anchor" '$0 == a { n++ } END { print n + 0 }' "$f")
	[ "$n" -eq 1 ] || die "$f: expected exactly one line '$anchor', found $n; re-check the patch for this Go version"
	awk -v a="$anchor" -v t="$text" -v m="$mode" '
		$0 == a {
			if (m == "before") { print t; print "" }
			if (m == "replace") { print t; next }
			print
			if (m == "after") print t
			next
		}
		{ print }
	' "$f" > "$f.lktmp"
	mv "$f.lktmp" "$f"
}

[ -f "$rt/mgcpacer.go" ] || die "$rt is not a Go runtime source tree"
[ ! -e "$rt/lkgctune.go" ] || die "$rt/lkgctune.go exists; patch already applied?"

# 1. gcOverAssistWork: the stock 64 KiB constant becomes a var in lkgctune.go.
edit mgcpacer.go replace "$(printf '\tgcOverAssistWork = 64 << 10')" \
	"$(printf '\t// gcOverAssistWork is a var in lkgctune.go (LK_GC_ASSIST_MIN_KIB).')"

# 2. Read the knobs once GOGC/GOMEMLIMIT are known.
edit proc.go after "$(printf '\tgcinit()')" "$(printf '\tlkGCTuneInit() // LiveKit: LK_GC_* knobs, see lkgctune.go')"

# 3. Skip mark assists while memory is well below the limit. Forgiving the debt
#    keeps the goroutine from parking to wait for background credit.
edit mgcmark.go before "$(printf '\tif gp := getg(); gp.bubble != nil {')" "$(printf '%s\n' \
	'	// LiveKit: no assists while memory in use is below LK_GC_ASSIST_OFF_BELOW' \
	'	// of GOMEMLIMIT; the background mark workers finish the cycle alone.' \
	'	if lkAssistOff() {' \
	'		gp.gcAssistBytes = 0' \
	'		return' \
	'	}')"

# 4, 5. gcGoalUtilization and gcBackgroundUtilization: the stock 0.25 constants
#    become vars in lkgctune.go (LK_GC_MARK_PERCENT). Both change together, so
#    the worker count, the pacer's cons/mark and runway, and the GC CPU limiter
#    all use the same fraction.
edit mgcpacer.go replace "$(printf '\tgcGoalUtilization = gcBackgroundUtilization')" \
	"$(printf '\t// gcGoalUtilization is a var in lkgctune.go (LK_GC_MARK_PERCENT).')"
edit mgcpacer.go replace "$(printf '\tgcBackgroundUtilization = 0.25')" \
	"$(printf '\t// gcBackgroundUtilization is a var in lkgctune.go (LK_GC_MARK_PERCENT).')"

cp "$here/lkgctune.go.in" "$rt/lkgctune.go"

echo "apply.sh: patched $rt (LK_GC_ASSIST_MIN_KIB, LK_GC_FORCE_PERIOD_SEC, LK_GC_ASSIST_OFF_BELOW, LK_GC_MARK_PERCENT)"
