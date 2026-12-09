#!/bin/bash
# Builds the distributable Korpora DMGs, two of the same version: Apple Silicon
# only (Korpora-<v>.dmg, the default download, smaller) and universal
# (Korpora-<v>-universal.dmg, Apple Silicon and Intel). For each: Release
# build (Developer ID signed, hardened runtime, bundled + signed pando -
# project.yml's Release config) -> signature and architecture checks -> app
# notarized + stapled -> DMG (with an Applications link) around the stapled
# app -> DMG signed, notarized + stapled -> Gatekeeper checks on a quarantined
# copy. Then one appcast for both. See docs/project-plan.md, "Goal - Ship a
# signed GitHub release", step 5, and "Universal build".
#
# Prerequisites:
#   - scripts/build-release-deps.sh has been run (pando built universal at the
#     release floor in release-deps/).
#   - A "Developer ID Application" identity for team 8YW3ZU8MFU in the
#     keychain.
#   - Notary credentials stored once under a keychain profile:
#       xcrun notarytool store-credentials korpora-notary \
#           --apple-id <Apple ID> --team-id 8YW3ZU8MFU
#     (or with --key/--key-id/--issuer for an App Store Connect API key).
#
# Usage:
#   scripts/make-release.sh                  # both DMGs and the appcast
#   scripts/make-release.sh --only universal # one of them (arm64|universal); the appcast needs
#                                            # the other DMG of this version in release/ already
#   scripts/make-release.sh --skip-notarize  # build + DMG + signature checks only, no appcast
#
# Env overrides: NOTARY_PROFILE (default korpora-notary), SIGN_IDENTITY
# (default "Developer ID Application"), DSYM_DIR (default ~/Developer/korpora-dsyms).
#
# Updates (docs/sparkle.md): both DMGs are signed with the EdDSA key in the
# login keychain and release/appcast.xml lists them, the Apple Silicon one
# first with <sparkle:hardwareRequirements>arm64</...>. Sparkle skips an item
# whose requirement fails and, of two items of the same version, takes the
# first: Apple Silicon Macs get the arm64 DMG, Intel Macs the universal one.
# Upload the DMGs, their .sha256 and appcast.xml to the GitHub release: the
# app reads .../releases/latest/download/appcast.xml. CFBundleVersion must go
# up with every release (Sparkle compares it). Optional release notes:
# docs/release-notes/<version>.md.
#
# Output: release/Korpora-<v>.dmg, release/Korpora-<v>-universal.dmg, a
# .sha256 next to each, release/appcast.xml. The debug symbols,
# Korpora-<v>[-universal].dSYM.zip, go to a private archive ($DSYM_DIR,
# default ~/Developer/korpora-dsyms): keep them (the binaries are stripped,
# so a crash report needs them) but don't upload them.
set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-korpora-notary}"
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
TEAM_ID="8YW3ZU8MFU"
NOTARIZE=yes
VARIANTS=(arm64 universal)
while [ $# -gt 0 ]; do
    case "$1" in
        --skip-notarize) NOTARIZE=no ;;
        --only) shift; case "${1:-}" in arm64|universal) VARIANTS=("$1") ;; *) echo "ERROR: --only arm64|universal" >&2; exit 1 ;; esac ;;
        *) echo "ERROR: unknown option $1" >&2; exit 1 ;;
    esac
    shift
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
DEP="$ROOT/release-deps"
OUT="$ROOT/release"

die() { echo "ERROR: $*" >&2; exit 1; }

# codesign --timestamp depends on Apple's timestamp server, which has been
# seen to return one transient bad response ("timestamps differ by N
# seconds") with a correct local clock. Retry instead of failing a release.
retry3() {
    local attempt
    for attempt in 1 2 3; do
        "$@" && return 0
        echo "    attempt $attempt/3 failed: $*" >&2
        sleep 5
    done
    return 1
}

# ------------------------------------------------------- preconditions ----
[ -f "$DEP/pando/build-ok" ] || die "release deps missing - run scripts/build-release-deps.sh first"
[ -x "$DEP/pando/build/pando-index" ] || die "release pando tools missing - run scripts/build-release-deps.sh first"
security find-identity -v -p codesigning | grep -q "\"$SIGN_IDENTITY: .*($TEAM_ID)\"" \
    || die "no valid '$SIGN_IDENTITY' identity for team $TEAM_ID in the keychain"
if [ "$NOTARIZE" = yes ]; then
    xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
        || die "notary profile '$NOTARY_PROFILE' missing or rejected - see the header for store-credentials"
fi
# The help book (docs/help.md): made from the sources as they are now, and with the docs of the pando it bundles.
PANDO_REF="$(grep -v '^#' "$ROOT/scripts/PANDO_REF" | grep -v '^$' | head -1)"
HELP_REF="$(/usr/libexec/PlistBuddy -c "Print :KorporaHelpPandoRef" "$ROOT/Korpora/Help/Korpora.help/Contents/Info.plist" 2>/dev/null || true)"
[ "$HELP_REF" = "$PANDO_REF" ] \
    || die "the help book has the docs of pando ${HELP_REF:-?}, the release bundles $PANDO_REF - run scripts/build-help.sh"
echo "==> Checking the help book against its sources"
"$ROOT/scripts/build-help.sh" --check || die "the help book is out of date - run scripts/build-help.sh and commit it"
if ! git -C "$ROOT" diff --quiet HEAD --; then
    echo "WARNING: uncommitted changes in $ROOT - they WILL be in this build." >&2
fi


# ------------------------------------------------------------- build ----
mkdir -p "$OUT"
PANDO_UNIVERSAL="$DEP/pando/build"
for arch in arm64 x86_64; do
    for binary in "$PANDO_UNIVERSAL/pando-index" "$PANDO_UNIVERSAL/libpando.dylib"; do
        lipo "$binary" -verify_arch "$arch" || die "$(basename "$binary") is not universal - run scripts/build-release-deps.sh"
    done
done

# The pando being bundled must read regular expressions as text (RE2, and PCRE2 for the rest): without it a
# class of Chinese characters matches single bytes of other characters. The engine's tests run against
# exactly this library (its arm64 half; the x86_64 half is the same source, checked under Rosetta when the
# universal build was set up - docs/project-plan.md, "Universal build").
echo "==> Regular expressions in the bundled pando (UnicodeRegexTests)"
UNICODE_LOG="$OUT/unicode-regex-tests.log"
( cd "$ROOT/KorporaEngine" && KORPORA_PANDO_LIB="$PANDO_UNIVERSAL/libpando.dylib" \
    swift test --filter UnicodeRegexTests ) > "$UNICODE_LOG" 2>&1 \
    || { tail -30 "$UNICODE_LOG" >&2; die "the bundled pando fails UnicodeRegexTests - log: $UNICODE_LOG"; }
grep -q "Executed 10 tests, with 0 failures" "$UNICODE_LOG" || die "UnicodeRegexTests did not run all 10 (skipped?) - log: $UNICODE_LOG"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/korpora-release.XXXXXX")"
# The staged copies of the app must not outlive the run: Launch Services
# registers every Korpora.app it sees under its bundle id, and stale copies
# in temp directories may leave the Dock showing an old icon.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
cleanup() {
    for mnt in "$STAGE"/*/mnt; do hdiutil detach "$mnt" >/dev/null 2>&1 || true; done
    # Deleting the files isn't enough: spctl/stapler/mounting register them,
    # and Launch Services registers the mounted copy asynchronously, so give
    # it a moment before unregistering.
    sleep 3
    for stale in "$STAGE"/*/dmgroot/Korpora.app "$STAGE"/*/mnt/Korpora.app; do
        "$LSREGISTER" -u "$stale" >/dev/null 2>&1 || true
    done
    rm -rf "$STAGE"
}
trap cleanup EXIT

# The Apple Silicon build bundles pando's arm64 half only.
PANDO_ARM64="$STAGE/pando-arm64"
mkdir -p "$PANDO_ARM64"
for binary in pando-index libpando.dylib; do
    lipo "$PANDO_UNIVERSAL/$binary" -thin arm64 -output "$PANDO_ARM64/$binary" || die "could not thin $binary to arm64"
done

# Notarize one artifact and staple its ticket. The app and the DMG are
# notarized separately so that *both* carry a stapled ticket: the DMG's
# covers first open of the download, the app's covers it after it has been
# dragged to /Applications - offline in both cases.
notarize() {  # <file-to-submit> <what-to-staple> <label>
    local submit="$1" staple="$2" label="$3"
    local result="$OUT/notary-$label.json" status sub_id
    echo "==> Notarizing $label (waits for Apple's verdict, usually minutes)"
    xcrun notarytool submit "$submit" --keychain-profile "$NOTARY_PROFILE" \
        --wait --output-format json > "$result" \
        || true   # non-zero on Invalid too; the status below decides
    status="$(plutil -extract status raw -o - "$result" 2>/dev/null || echo unknown)"
    sub_id="$(plutil -extract id raw -o - "$result" 2>/dev/null || echo '')"
    echo "    submission $sub_id: $status"
    if [ -n "$sub_id" ]; then
        xcrun notarytool log "$sub_id" --keychain-profile "$NOTARY_PROFILE" \
            "$OUT/notary-$label-log.json" >/dev/null 2>&1 || true
    fi
    [ "$status" = "Accepted" ] \
        || die "$label notarization not accepted (status: $status) - Apple's log: $OUT/notary-$label-log.json"
    retry3 xcrun stapler staple "$staple" >/dev/null
    xcrun stapler validate "$staple" >/dev/null || die "stapled ticket on $label does not validate"
    echo "    stapled + validated: $staple"
}

VERSION=""
SPARKLE_BIN=""
# Build, sign, check, notarize and package one variant.
package() {  # arm64 | universal
    local variant="$1" archs pando suffix derived
    case "$variant" in
        arm64)     archs="arm64";        pando="$PANDO_ARM64";     suffix="" ;;
        universal) archs="arm64 x86_64"; pando="$PANDO_UNIVERSAL"; suffix="-universal" ;;
    esac
    derived="$DEP/DerivedData-$variant"
    echo
    echo "======== $variant ($archs)"
    echo "==> Building Release (clean)"
    local build_log="$OUT/build-$variant.log"
    PANDO_BUILD_DIR="$pando" xcodebuild -project "$ROOT/Korpora/Korpora.xcodeproj" -scheme Korpora \
        -configuration Release -derivedDataPath "$derived" ARCHS="$archs" ONLY_ACTIVE_ARCH=NO clean build \
        > "$build_log" 2>&1 \
        || { tail -30 "$build_log" >&2; die "xcodebuild failed - full log: $build_log"; }
    local app="$derived/Build/Products/Release/Korpora.app"
    [ -d "$app" ] || die "build succeeded but $app is missing"

    local version build
    version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
    build="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$app/Contents/Info.plist")"
    echo "    Korpora $version ($build)"
    [ -z "$VERSION" ] || [ "$VERSION" = "$version" ] || die "the variants have different versions ($VERSION, $version)"
    VERSION="$version"

    # Sparkle's tools come with the package the build just resolved. The release
    # must be signed with the key the app's SUPublicEDKey names, or no installed
    # copy will accept the update: check before the long notarization, not after.
    SPARKLE_BIN="$derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
    [ -x "$SPARKLE_BIN/generate_appcast" ] || die "Sparkle's tools not found at $SPARKLE_BIN"
    local app_key keychain_key
    app_key="$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$app/Contents/Info.plist")"
    keychain_key="$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null)" \
        || die "no Sparkle signing key in the login keychain (see docs/sparkle.md)"
    [ "$keychain_key" = "$app_key" ] || die "the keychain's Sparkle key ($keychain_key) is not the app's SUPublicEDKey ($app_key)"

    # ---------------------------------------------------- Sparkle signing ----
    # Sparkle ships its nested code (Updater.app, Autoupdate, the two XPC
    # services) signed with its own identity and no secure timestamp, which the
    # notary service rejects; Xcode only re-signs the framework itself. Re-sign
    # inside-out with ours (the XPC services keep their own entitlements), then
    # the framework, then the app, whose seal covers the framework.
    local sparkle="$app/Contents/Frameworks/Sparkle.framework" item
    if [ -d "$sparkle" ]; then
        echo "==> Re-signing Sparkle"
        local sparkle_b="$sparkle/Versions/B"
        for item in "$sparkle_b/XPCServices/Installer.xpc" "$sparkle_b/XPCServices/Downloader.xpc" \
                    "$sparkle_b/Autoupdate" "$sparkle_b/Updater.app" "$sparkle"; do
            [ -e "$item" ] || die "Sparkle layout changed, missing: ${item#"$app/"}"
            retry3 codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime \
                --preserve-metadata=entitlements "$item" \
                || die "could not sign ${item#"$app/"}"
        done
        retry3 codesign --force --sign "$SIGN_IDENTITY" --timestamp --options runtime \
            --preserve-metadata=entitlements "$app" || die "could not re-sign the app"
    fi

    # ------------------------------------------------ signature checks ----
    echo "==> Checking signatures"
    local signed=("$app" "$app/Contents/Helpers/pando-index" "$app/Contents/Frameworks/libpando.dylib") bin info
    [ -d "$sparkle" ] && signed+=("$sparkle" "$sparkle/Versions/B/Updater.app" "$sparkle/Versions/B/Autoupdate" \
        "$sparkle/Versions/B/XPCServices/Installer.xpc" "$sparkle/Versions/B/XPCServices/Downloader.xpc")
    for bin in "${signed[@]}"; do
        info="$(codesign -dvv "$bin" 2>&1)" || die "not signed: $bin"
        grep -q "^Authority=Developer ID Application: .*($TEAM_ID)" <<<"$info" \
            || die "not signed with Developer ID ($TEAM_ID): $bin"
        grep -q "flags=0x10000(runtime)" <<<"$info" || die "hardened runtime missing: $bin"
        grep -q "^Timestamp=" <<<"$info" || die "no secure timestamp: $bin"
        echo "    ok: ${bin#"$app/"}"
    done
    codesign --verify --deep --strict "$app" || die "codesign --verify --deep --strict failed"
    # The notary service rejects the debugger-attach entitlement; catch it here
    # rather than after an upload round trip.
    if codesign -d --entitlements - "$app" 2>/dev/null | grep -q get-task-allow; then
        die "app is signed with com.apple.security.get-task-allow (CODE_SIGN_INJECT_BASE_ENTITLEMENTS must be NO for Release)"
    fi
    # Frameworks are bundles (otool wants the binary inside), so look at the
    # Mach-O files by name: the dylibs and each framework's main binary.
    local linked=("$app/Contents/MacOS/Korpora" "$app/Contents/Helpers/"* "$app/Contents/Frameworks/"*.dylib) fw
    for fw in "$app/Contents/Frameworks/"*.framework; do
        [ -d "$fw" ] && linked+=("$fw/Versions/Current/$(basename "$fw" .framework)")
    done
    if otool -L "${linked[@]}" | grep -q /opt/homebrew; then
        die "a binary still links a /opt/homebrew library"
    fi
    # Every binary has the variant's architectures; the app and pando no others (Sparkle comes universal).
    local binary arch
    for binary in "${linked[@]}"; do
        for arch in $archs; do
            lipo "$binary" -verify_arch "$arch" || die "$(basename "$binary") has no $arch slice ($(lipo -archs "$binary"))"
        done
    done
    for binary in "$app/Contents/MacOS/Korpora" "$app/Contents/Helpers/pando-index" "$app/Contents/Frameworks/libpando.dylib"; do
        [ "$(lipo -archs "$binary" | tr ' ' '\n' | sort | xargs)" = "$(echo $archs | tr ' ' '\n' | sort | xargs)" ] \
            || die "$(basename "$binary") is $(lipo -archs "$binary"), expected $archs"
    done
    echo "    architectures: $archs"

    # Keep the dSYM: the shipped binary is stripped and can't be symbolicated
    # without it. It is private, not part of the release: archived outside
    # release/, which holds what is uploaded.
    local dsym_dir="${DSYM_DIR:-$HOME/Developer/korpora-dsyms}"
    if [ -d "$app.dSYM" ]; then
        mkdir -p "$dsym_dir"
        rm -f "$dsym_dir/Korpora-$VERSION$suffix.dSYM.zip"
        ditto -c -k --keepParent "$app.dSYM" "$dsym_dir/Korpora-$VERSION$suffix.dSYM.zip"
        echo "    dSYM (private, not for upload): $dsym_dir/Korpora-$VERSION$suffix.dSYM.zip"
    else
        echo "WARNING: no dSYM at $app.dSYM - this build can't be symbolicated." >&2
    fi

    local stage="$STAGE/$variant"
    mkdir -p "$stage/dmgroot"
    ditto "$app" "$stage/dmgroot/Korpora.app"
    local staged_app="$stage/dmgroot/Korpora.app"
    if [ "$NOTARIZE" = yes ]; then
        ditto -c -k --keepParent "$staged_app" "$stage/Korpora.zip"
        notarize "$stage/Korpora.zip" "$staged_app" "app$suffix"
    fi

    # -------------------------------------------------------------- DMG ----
    local dmg="$OUT/Korpora-$VERSION$suffix.dmg"
    echo "==> Creating $dmg"
    ln -s /Applications "$stage/dmgroot/Applications"
    hdiutil create -volname "Korpora $VERSION" -srcfolder "$stage/dmgroot" \
        -fs HFS+ -format UDZO -ov "$dmg" >/dev/null
    retry3 codesign --force --sign "$SIGN_IDENTITY" --timestamp "$dmg" \
        || die "signing the DMG failed"

    if [ "$NOTARIZE" = yes ]; then
        notarize "$dmg" "$dmg" "dmg$suffix"

        # -------------------------------------------- Gatekeeper checks ----
        # Assess a quarantined copy - what a browser download looks like.
        echo "==> Gatekeeper assessment (quarantined copy)"
        local qcopy="$stage/downloaded.dmg" mnt="$stage/mnt" gk_ok=yes
        cp "$dmg" "$qcopy"
        xattr -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" "$qcopy"
        spctl --assess --type open --context context:primary-signature -vv "$qcopy" \
            || die "Gatekeeper rejected the DMG"
        mkdir "$mnt"
        hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$qcopy" >/dev/null
        spctl --assess --type execute -vv "$mnt/Korpora.app" || gk_ok=no
        xcrun stapler validate "$mnt/Korpora.app" >/dev/null || gk_ok=no
        hdiutil detach "$mnt" >/dev/null
        [ "$gk_ok" = yes ] || die "Gatekeeper rejected the app inside the DMG, or its ticket is missing"
    fi
    (cd "$OUT" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
}

for variant in "${VARIANTS[@]}"; do package "$variant"; done

# ----------------------------------------------------------- appcast ----
# One appcast for both DMGs of this version, built or (with --only) already in
# release/. Each item is made by generate_appcast (after stapling: the EdDSA
# signature covers the DMG's final bytes), which gives an arm64-only build the
# hardware requirement arm64 itself; the Apple Silicon item goes first, so
# Intel Macs skip it and take the universal one.
if [ "$NOTARIZE" = yes ]; then
    echo
    echo "==> Writing the appcast"
    NOTES="$ROOT/docs/release-notes/$VERSION.md"
    for suffix in "" "-universal"; do
        dmg="$OUT/Korpora-$VERSION$suffix.dmg"
        [ -f "$dmg" ] || die "the appcast needs both DMGs: $dmg is missing (build it, or run without --only)"
        feed="$STAGE/appcast$suffix"
        mkdir -p "$feed"
        cp "$dmg" "$feed/"
        embed=()
        if [ -f "$NOTES" ]; then cp "$NOTES" "$feed/Korpora-$VERSION$suffix.md"; embed=(--embed-release-notes); fi
        "$SPARKLE_BIN/generate_appcast" --download-url-prefix "https://github.com/ufal/Korpora/releases/download/v$VERSION/" \
            ${embed[@]+"${embed[@]}"} "$feed" > "$OUT/appcast$suffix.log" 2>&1 \
            || { tail -20 "$OUT/appcast$suffix.log" >&2; die "generate_appcast failed - log: $OUT/appcast$suffix.log"; }
        grep -q "sparkle:edSignature" "$feed/appcast.xml" || die "the appcast for Korpora-$VERSION$suffix.dmg has no EdDSA signature"
    done
    python3 - "$STAGE/appcast/appcast.xml" "$STAGE/appcast-universal/appcast.xml" "$OUT/appcast.xml" <<'PY'
import sys
arm, universal, out = open(sys.argv[1]).read(), open(sys.argv[2]).read(), sys.argv[3]
def item(xml):
    assert xml.count("<item>") == 1, "expected one item"
    return xml.index("<item>"), xml.index("</item>") + len("</item>")
a0, a1 = item(arm)
u0, u1 = item(universal)
# generate_appcast marks an arm64-only build itself; make sure, and that the universal item has no requirement.
req = "<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>"
arm_item = arm[a0:a1]
if req not in arm_item:
    arm_item = arm_item.replace("</item>", "    " + req + "\n        </item>", 1)
assert "hardwareRequirements" not in universal[u0:u1], "the universal item must not require arm64"
merged = arm[:a0] + arm_item + "\n        " + universal[u0:u1] + arm[a1:]
open(out, "w").write(merged)
PY
    [ "$(grep -c "<item>" "$OUT/appcast.xml")" = 2 ] || die "the appcast should list two items"
    [ "$(grep -c "<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>" "$OUT/appcast.xml")" = 1 ] \
        || die "exactly the first (Apple Silicon) item should require arm64"
    echo "    $OUT/appcast.xml (Apple Silicon: Korpora-$VERSION.dmg; Intel: Korpora-$VERSION-universal.dmg)"
else
    echo "==> Skipped notarization (--skip-notarize): these DMGs are NOT distributable, and no appcast is written"
fi

# ----------------------------------------------------------- output ----
echo
echo "Done:"
for variant in "${VARIANTS[@]}"; do
    suffix=""; [ "$variant" = universal ] && suffix="-universal"
    cat "$OUT/Korpora-$VERSION$suffix.dmg.sha256"
done
