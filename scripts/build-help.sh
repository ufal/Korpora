#!/bin/bash
# Builds Korpora's help book, Korpora/Help/Korpora.help (docs/help.md), from:
#   - docs/help/*.md and docs/help/images/: Korpora's own pages;
#   - docs/release-notes/*.md: What's New;
#   - pando's wiki at the pando the app bundles (scripts/PANDO_REF), so the docs match the engine;
#   - the UD guidelines (UniversalDependencies/docs) at the release tag $UD_TAG below.
# The book is committed: the app build needs neither this script nor the network. Run it after changing any of the
# above, after `scripts/pando-spike.sh pin`, and for a new UD release (change UD_TAG).
#
# Usage:
#   scripts/build-help.sh           # build the book, index it for Help's search, check it
#   scripts/build-help.sh --check   # build into a temporary folder and fail if the committed book differs
#
# The sources it fetches (pando, UD docs) and the builder's build go to release-deps/ (ignored by git).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
UD_TAG="r2.19"
PANDO_REF="$(grep -v '^#' "$SCRIPT_DIR/PANDO_REF" | grep -v '^$' | head -1)"
DEP="$ROOT/release-deps"
SOURCES="$DEP/help-sources"
BOOK="$ROOT/Korpora/Help/Korpora.help"
PLIST="$ROOT/Korpora/Korpora/Info.plist"

CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

mkdir -p "$SOURCES"

# pando's wiki at the pinned ref: from build-release-deps.sh's clone when it has that commit, else a clone of our own.
PANDO_GIT="$DEP/pando-src"
if ! git -C "$PANDO_GIT" cat-file -e "$PANDO_REF^{commit}" 2>/dev/null; then
    PANDO_GIT="$SOURCES/pando"
    [ -d "$PANDO_GIT/.git" ] || git clone -q --filter=blob:none https://github.com/ufal/pando.git "$PANDO_GIT"
    git -C "$PANDO_GIT" cat-file -e "$PANDO_REF^{commit}" 2>/dev/null || git -C "$PANDO_GIT" fetch -q origin
fi
WIKI="$SOURCES/pando-wiki-$PANDO_REF"
if [ ! -d "$WIKI" ]; then
    mkdir -p "$WIKI.tmp"
    git -C "$PANDO_GIT" archive "$PANDO_REF" wiki | tar -x -C "$WIKI.tmp"
    mv "$WIKI.tmp/wiki" "$WIKI" && rmdir "$WIKI.tmp"
fi

UD="$SOURCES/ud-docs-$UD_TAG"
[ -d "$UD/_u-pos" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "$UD_TAG" \
    https://github.com/UniversalDependencies/docs.git "$UD"

echo "==> Building help-builder"
swift build -c release --package-path "$SCRIPT_DIR/help-builder" --scratch-path "$DEP/help-builder-build" 2>&1 \
    | grep -E "error|warning: |Compiling|Build complete" | grep -v "^\[" || true
BUILDER="$DEP/help-builder-build/release/help-builder"
[ -x "$BUILDER" ] || { echo "ERROR: help-builder didn't build" >&2; exit 1; }

OUT="$BOOK"
if [ $CHECK = 1 ]; then
    TMP="$(mktemp -d "${TMPDIR:-/tmp}/korpora-help.XXXXXX")"
    trap 'rm -rf "$TMP"' EXIT
    OUT="$TMP/Korpora.help"
fi

echo "==> Building $(basename "$OUT") (pando $PANDO_REF, UD $UD_TAG)"
mkdir -p "$(dirname "$OUT")"
"$BUILDER" build --out "$OUT" \
    --korpora "$ROOT/docs/help" --release-notes "$ROOT/docs/release-notes" \
    --pando-wiki "$WIKI" --pando-ref "$PANDO_REF" --ud-docs "$UD" --ud-tag "$UD_TAG" \
    --version "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$PLIST")" \
    --build "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$PLIST")"
"$BUILDER" check "$OUT"

if [ $CHECK = 1 ]; then
    # The pages, not the search index (Help builds its own for a local book; ours is for older systems' sake).
    if diff -rq -x '*.cshelpindex' "$OUT" "$BOOK" >/dev/null; then
        echo "help book is up to date"
    else
        diff -rq -x '*.cshelpindex' "$OUT" "$BOOK" | head -20
        echo "ERROR: Korpora/Help/Korpora.help is out of date: run scripts/build-help.sh" >&2
        exit 1
    fi
    exit 0
fi

echo "==> Indexing for Help's search"
LPROJ="$OUT/Contents/Resources/en.lproj"
hiutil -I corespotlight -Caf "$OUT/Contents/Resources/Korpora.cshelpindex" "$LPROJ"
echo "    $(hiutil -I corespotlight -Ff "$OUT/Contents/Resources/Korpora.cshelpindex" | wc -l | tr -d ' ') pages indexed"
echo "Done: $OUT"
