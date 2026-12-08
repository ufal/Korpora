#!/bin/bash
# Korpora's patches to pando (scripts/pando-patches/*.patch), applied to a pando checkout before it is built
# and taken back out after, so the checkout stays as upstream has it. Used by build-release-deps.sh (the
# shipped app) and pando-spike.sh (the dev build).
#
# Each patch is temporary, for something pando doesn't do yet; its header says which issue. Now:
#   pcre2-fallback.patch   ufal/pando#2: PCRE2 instead of std::regex for backreferences and lookaround,
#                          which matched UTF-8 bytes, not characters (docs/pando-pcre2.md)
# When a patch no longer applies, upstream has changed that code, most likely by fixing the issue: this stops
# the build. Check the issue, and when it is fixed remove the patch (and PCRE2 from build-re2.sh if no patch
# needs it).
#
# Usage: scripts/pando-patches.sh apply|revert PANDO_SOURCE_DIR
set -euo pipefail

MODE="${1:?usage: pando-patches.sh apply|revert PANDO_SOURCE_DIR}"
SRC="${2:?usage: pando-patches.sh apply|revert PANDO_SOURCE_DIR}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pando-patches"

die() { echo "ERROR: $*" >&2; exit 1; }
shopt -s nullglob
patches=("$DIR"/*.patch)

case "$MODE" in
apply)
    for patch in "${patches[@]}"; do
        name="$(basename "$patch")"
        if git -C "$SRC" apply --check "$patch" 2>/dev/null; then
            git -C "$SRC" apply "$patch"
            echo "==> pando patched: $name"
        elif git -C "$SRC" apply -R --check "$patch" 2>/dev/null; then
            echo "==> pando patched already: $name"
        else
            die "scripts/pando-patches/$name no longer applies to pando $(git -C "$SRC" rev-parse --short HEAD).
       Upstream changed that code: has the issue it works around been fixed (see scripts/pando-patches.sh)?
       If so, remove the patch; if not, update it to the new code."
        fi
    done
    ;;
revert)
    # Newest first, each only if it is in.
    for ((i = ${#patches[@]} - 1; i >= 0; i--)); do
        patch="${patches[$i]}"
        if git -C "$SRC" apply -R --check "$patch" 2>/dev/null; then
            git -C "$SRC" apply -R "$patch"
        fi
    done
    ;;
*) die "usage: pando-patches.sh apply|revert PANDO_SOURCE_DIR" ;;
esac
