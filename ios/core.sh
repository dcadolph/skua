#!/bin/zsh
# Build the Go core the apps link, and check that a built one is current.
#
#   ios/core.sh build            build Frameworks/SkuaCore.xcframework
#   ios/core.sh check            stop unless that framework holds the Go code here
#   ios/core.sh check <path>...  the same for a built app or an archive
#
# The build stamps the core with the commit it came from. The check compares the
# Go code at that commit with the Go code in this tree, so a commit that changes
# only Swift does not call for a rebuild. A core built from uncommitted Go code
# gets no stamp and never passes.
set -euo pipefail
from=$PWD
cd "${0:A:h}/.."

framework=ios/Frameworks/SkuaCore.xcframework
mark=skuacore-commit:
source=(':(glob)*.go' ':(glob)mobile/*.go' go.mod go.sum ':(exclude,glob)**/*_test.go')

# changed <commit>: list the core's source files that differ from that commit.
changed() {
	git diff --name-only "$1" -- $source
	git ls-files --others --exclude-standard -- $source
}

# build binds the core, stamped when its source is committed.
build() {
	local stamp=()
	if [[ -z "$(changed HEAD)" ]]; then
		stamp=(-ldflags "-X github.com/dcadolph/skua/mobile.commit=$mark$(git rev-parse HEAD)")
	else
		echo "core: the Go code has uncommitted changes, so this build is not stamped" >&2
	fi
	gomobile bind -target=ios,iossimulator,macos -iosversion=17.0 $stamp -o $framework ./mobile
}

# check <path>: stop unless every core under the path matches this tree.
check() {
	local built files
	[[ -e "$1" ]] || { echo "core: $1: not found" >&2; return 1 }
	built=(${(f)"$({ LC_ALL=C grep -raohE "${mark}[0-9a-f]{40}" "$1" || true } | sort -u)"})
	if (( $#built != 1 )); then
		echo "core: $1: want one commit, found $#built. Rebuild with ios/core.sh build" >&2
		return 1
	fi
	built=${built[1]#$mark}
	if ! git cat-file -e "$built^{commit}" 2>/dev/null; then
		echo "core: $1: built from $built, which is not in this repository" >&2
		return 1
	fi
	files="$(changed $built)"
	if [[ -n "$files" ]]; then
		echo "core: $1: built from ${built:0:7}, and this Go code differs:\n$files" >&2
		return 1
	fi
	echo "core: $1: current, built from ${built:0:7}"
}

case "${1:-}" in
build) build ;;
check)
	shift
	(( $# )) || check $framework
	for built in "$@"; do
		[[ "$built" == /* ]] || built="$from/$built"
		check "$built"
	done
	;;
*) echo "usage: ios/core.sh build | check [path...]" >&2; exit 2 ;;
esac
