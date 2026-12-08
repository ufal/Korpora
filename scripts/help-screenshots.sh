#!/bin/bash
# Takes the help book's screenshots (docs/help/images/*.png, docs/help.md step 4) in a Debug build of Korpora, with
# the tutorial's corpus, UD English EWT, imported into a corpora folder of its own (release-deps/help-shots/), so the
# library of whoever runs it is neither shown nor touched.
#
# Each picture is a concordance document written here (a query, a selected line, its analysis windows) opened in a
# fresh launch, plus a launch argument for what a click would do (ScreenshotHook.swift, Debug builds only). The
# windows are captured by help-shots with the sheets and popovers in front of them.
#
#   scripts/help-screenshots.sh            # all of them
#   scripts/help-screenshots.sh tree       # only those whose name contains "tree"
#
# Needs: Screen Recording for the terminal (System Settings > Privacy & Security), pando built by
# scripts/pando-spike.sh build, the UD treebanks (scripts/pando-spike.sh ud). Korpora must not be running. It takes
# over the screen for a few minutes. Korpora's settings are put aside for the run (the pictures show the defaults) and
# put back at the end. Then run scripts/build-help.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SCRIPT_DIR")"
WORK="${PANDO_WORK:-$HOME/Developer/pando-work}"
DEP="$ROOT/release-deps"
SHOTS="$DEP/help-shots"
OUT="$ROOT/docs/help/images"
DD="$DEP/help-dd"
APP="$DD/Build/Products/Debug/Korpora.app"
TOOLS="$DEP/help-builder-build/release/help-shots"
DOMAIN="cz.cuni.mff.ufal.korpora"
FILTER="${1:-}"
EWT="$(ls -d "$WORK"/ud-data/ud-treebanks-v2.*/UD_English-EWT 2>/dev/null | sort -V | tail -1)"

[ -n "$EWT" ] || { echo "ERROR: no UD_English-EWT under $WORK/ud-data (scripts/pando-spike.sh ud)" >&2; exit 1; }
if pgrep -f "Korpora.app/Contents/MacOS/Korpora" >/dev/null; then
    echo "ERROR: Korpora is running; quit it first" >&2; exit 1
fi

echo "==> Building Korpora (Debug) and help-shots"
xcodebuild -project "$ROOT/Korpora/Korpora.xcodeproj" -scheme Korpora -configuration Debug -derivedDataPath "$DD" build \
    2>&1 | grep -E " error:|\*\* BUILD" || true
swift build -c release --package-path "$SCRIPT_DIR/help-builder" --scratch-path "$DEP/help-builder-build" --product help-shots \
    2>&1 | grep -E "error|Build complete" || true

export KORPORA_DEFAULT_CORPORA_DIRECTORY="$SHOTS/Corpora"
export KORPORA_LINKED_CORPORA_DIRECTORY="$SHOTS/Linked"
export KORPORA_PANDO_LIB="$WORK/pando/build/libpando.dylib"
export KORPORA_PANDO_INDEX="$WORK/pando/build/pando-index"
mkdir -p "$SHOTS/Corpora" "$SHOTS/Linked" "$SHOTS/docs" "$OUT"
CORPUS="UD English EWT"
if [ ! -d "$SHOTS/Corpora/$CORPUS" ]; then
    echo "==> Importing $CORPUS"
    "$TOOLS" import "$CORPUS" "$EWT"/*.conllu
fi

# Another Korpora shares the settings this script puts aside (and would write them back): none may run.
if pgrep -fl "Korpora.app/Contents/MacOS/Korpora" | grep -v "$APP" >/dev/null; then
    echo "ERROR: quit Korpora first (it shares the settings the screenshots put aside)" >&2; exit 1
fi

# Quits the Debug Korpora at once and waits until it is gone: a Korpora that quits normally writes its settings back
# as it goes, after they were put aside.
stop() {
    pkill -9 -f "$APP/Contents/MacOS/Korpora" 2>/dev/null || true
    while pgrep -f "$APP/Contents/MacOS/Korpora" >/dev/null; do sleep 0.2; done
}

# Korpora's settings aside, put back however the script ends.
BACKUP="$SHOTS/settings-backup.plist"
defaults export "$DOMAIN" "$BACKUP" 2>/dev/null || rm -f "$BACKUP"
restore() {
    stop
    defaults delete "$DOMAIN" 2>/dev/null || true
    [ -f "$BACKUP" ] && defaults import "$DOMAIN" "$BACKUP"
    echo "==> Korpora's settings are back"
}
trap restore EXIT

# document NAME QUERY [ANALYSES-JSON]: a concordance of the tutorial corpus.
document() {
    local query="${2//\\/\\\\}"; query="${query//\"/\\\"}"
    printf '{"formatVersion":3,"engine":"pando","corpusName":"%s","initialQuery":"%s","leftContext":"-5","rightContext":"5","kwicAttr":"form","operations":[],"analyses":%s,"viewState":{"topRow":0}}\n' \
        "$CORPUS" "$query" "${3:-[]}" > "$SHOTS/docs/$1.corpconc"
    echo "$SHOTS/docs/$1.corpconc"
}

# shot NAME WINDOW-TITLE WAIT DOCUMENT|- [launch arguments…]
shot() {
    local name="$1" title="$2" wait="$3" doc="$4"; shift 4
    [[ -z "$FILTER" || "$name" == *"$FILTER"* ]] || return 0
    stop
    defaults delete "$DOMAIN" 2>/dev/null || true
    local files=(); [ "$doc" != "-" ] && files=("$doc")
    open -n -a "$APP" --env KORPORA_DEFAULT_CORPORA_DIRECTORY="$KORPORA_DEFAULT_CORPORA_DIRECTORY" \
        --env KORPORA_LINKED_CORPORA_DIRECTORY="$KORPORA_LINKED_CORPORA_DIRECTORY" \
        --env KORPORA_PANDO_LIB="$KORPORA_PANDO_LIB" --env KORPORA_PANDO_INDEX="$KORPORA_PANDO_INDEX" \
        ${files[@]+"${files[@]}"} --args -ApplePersistenceIgnoreState YES "$@"
    sleep "$wait"
    "$TOOLS" shoot Korpora "$title" "$OUT/$name.png"
}

SIZE=(-KorporaScreenshotWindowSize 900x520)
VO='v:[upos="VERB"] > o:[deprel="obj"]'

echo "==> Screenshots into ${OUT#$ROOT/}"
shot new-concordance "Untitled" 5 - -KorporaScreenshotLaunchAction newDocument:
shot concordance "Verbs and objects" 8 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}"
shot query-tree-sibling "Subject and object" 8 "$(document "Subject and object" 'v:[upos="VERB"] > s:[deprel="nsubj"] ~ o:[deprel="obj"]')" "${SIZE[@]}"
shot tree "Extended Context" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotRow 5 -KorporaScreenshotAction treeWindow
shot arcs-window "Extended Context" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotRow 5 -KorporaScreenshotAction arcsWindow
shot arcs-under-line "Verbs and objects" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -lineExpansion dependencyArcs \
    -KorporaScreenshotRow 2 -KorporaScreenshotAction expandArcs
shot attributes "Verbs and objects" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotAction attributesTapped:
shot sort "Verbs and objects" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotAction sortTapped:
shot frequency-composer "Verbs and objects" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotRow 0 -KorporaScreenshotAction frequenciesTapped:
shot frequencies "Frequenc" 12 "$(document "Objects counted" "$VO" '[{"kind":"frequency","fields":[{"node":"v","attribute":"lemma","ignoreCase":false},{"node":"o","attribute":"lemma","ignoreCase":false}],"sortKeys":[],"minFrequency":1}]')" "${SIZE[@]}"
shot collocation-composer "Verbs and objects" 10 "$(document "Verbs and objects" "$VO")" "${SIZE[@]}" -KorporaScreenshotRow 0 -KorporaScreenshotAction collocationsTapped:
# (Built first: bash 3.2 garbles quotes nested in "$(… "$(…)")".)
COLLOCATION="$("$TOOLS" collocation lemma)"
COLLOCATIONS='[{"kind":"collocation","collocation":'"$COLLOCATION"'}]'
shot collocations "Colloc" 12 "$(document "Collocations of time" '[lemma="time"]' "$COLLOCATIONS")" "${SIZE[@]}"
shot dispersion "Dispersion" 12 "$(document "Dispersion of email" '[lemma="email"]' '[{"kind":"dispersion"}]')" "${SIZE[@]}"
shot settings-corpora "Corpora" 5 - -KorporaScreenshotSettings corpora
shot settings-appearance "Appearance" 5 - -KorporaScreenshotSettings appearance
shot settings-concordance "Concordance" 5 - -KorporaScreenshotSettings concordance
shot settings-trees "Trees" 5 - -KorporaScreenshotSettings trees
echo "Done. Now scripts/build-help.sh"
