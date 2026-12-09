#!/bin/sh
# q: manage the playground and the archive of cleared quests.
#
#   ./q new <rank> <id>      start a quest in playground/src/main.rs (the old playground is stashed first)
#   ./q save [-f]            archive the playground to quests/src/bin/<rank>-<id>.rs and reset it
#   ./q load <rank>/<id>     copy an archived quest back into the playground to keep working on it
#   ./q run <rank>/<id> [args...]   run an archived quest without touching the playground
#   ./q play [args...]       run the playground (add --release before the args for an optimized build)
#   ./q test                 run every test: playground, archived quests, hunter and projects
#   ./q add <crate>...       add a dependency to the playground and the archive at once
#   ./q list                 list archived quests
#   ./q stash                list stashed playgrounds (nothing is ever thrown away)
#
# If ROADMAPS points to your clone of the roadmaps repository, `new` copies the
# quest brief into the playground header:  export ROADMAPS=~/src/roadmaps

set -eu
cd "$(dirname "$0")"

PLAY=playground/src/main.rs
TEMPLATE=templates/main.rs
BIN=quests/src/bin
ROADMAP_ID=${ROADMAP_ID:-rust}

die() { echo "q: $*" >&2; exit 1; }

quest_of() {   # prints rank/id from the "Quest:" header line, or "none"
    sed -n 's|^//! Quest: *\([^ ]*\).*|\1|p' "$1" 2>/dev/null | head -n 1
}

archived() {   # rank/id -> path of the archived file
    echo "$BIN/$(echo "$1" | sed 's|\.rs$||; s|/|-|').rs"
}

stash() {      # keep a copy of the current playground unless it is pristine or already archived
    [ -f "$PLAY" ] || return 0
    cmp -s "$PLAY" "$TEMPLATE" && return 0
    q=$(quest_of "$PLAY")
    if [ -n "$q" ] && [ "$q" != none ] && cmp -s "$PLAY" "$(archived "$q")"; then return 0; fi
    mkdir -p .stash
    dest=".stash/$(date +%Y%m%d-%H%M%S)-$(echo "${q:-none}" | tr / -).rs"
    cp "$PLAY" "$dest"
    echo "q: stashed the previous playground in $dest"
}

# Cargo needs the playground to exist, so a fresh clone gets the template.
[ -f "$PLAY" ] || cp "$TEMPLATE" "$PLAY"

cmd=${1:-help}
[ $# -gt 0 ] && shift

case "$cmd" in
new)
    [ $# -eq 2 ] || die "usage: ./q new <rank> <quest-id>   (for example: ./q new e hello-cargo)"
    rank=$(echo "$1" | tr 'A-Z' 'a-z'); id=$2
    [ -f "$(archived "$rank/$id")" ] && die "$(archived "$rank/$id") already exists. Use ./q load $rank/$id"
    stash
    {
        echo "//! Quest: $rank/$id"
        echo "//! Started: $(date +%Y-%m-%d)"
        if [ -n "${ROADMAPS:-}" ] && [ -f "$ROADMAPS/system.py" ]; then
            echo "//!"
            NO_COLOR=1 python3 "$ROADMAPS/system.py" show "$ROADMAP_ID" "$id" 2>/dev/null | sed 's|^|//! |' || true
        fi
        echo
        sed '1,/^$/d' "$TEMPLATE"
    } > "$PLAY"
    echo "q: playground ready for $rank/$id"
    ;;
save)
    force=0; [ "${1:-}" = "-f" ] && force=1
    q=$(quest_of "$PLAY")
    [ -n "$q" ] && [ "$q" != none ] || die "the playground has no '//! Quest: <rank>/<id>' header. Start quests with ./q new"
    dest=$(archived "$q")
    if [ -f "$dest" ] && [ $force -eq 0 ] && ! cmp -s "$PLAY" "$dest"; then
        die "$dest exists and differs. Use ./q save -f to overwrite it"
    fi
    cp "$PLAY" "$dest"
    cp "$TEMPLATE" "$PLAY"
    echo "q: saved $dest and reset the playground"
    echo "q: next: git add $dest && git commit -m \"Clear quest $q\""
    ;;
load)
    [ $# -eq 1 ] || die "usage: ./q load <rank>/<id>"
    src=$(archived "$1")
    [ -f "$src" ] || die "no such quest: $src"
    stash
    cp "$src" "$PLAY"
    echo "q: loaded $src into the playground"
    ;;
run)
    [ $# -ge 1 ] || die "usage: ./q run <rank>/<id> [args...]"
    src=$(archived "$1"); shift
    [ -f "$src" ] || die "no such quest: $src"
    exec cargo run -q -p quests --bin "$(basename "$src" .rs)" -- "$@"
    ;;
play)
    if [ "${1:-}" = "--release" ]; then shift; exec cargo run -q --release -p playground -- "$@"; fi
    exec cargo run -q -p playground -- "$@"
    ;;
test)
    exec cargo test --workspace "$@"
    ;;
add)
    [ $# -ge 1 ] || die "usage: ./q add <crate>[@version] [--features ...]"
    cargo add -p playground "$@"
    exec cargo add -p quests "$@"
    ;;
list)
    find "$BIN" -name '*.rs' | sed "s|^$BIN/||; s|\.rs$||; s|-|/|" | sort
    ;;
stash)
    ls -1 .stash 2>/dev/null || echo "q: stash is empty"
    ;;
*)
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
    ;;
esac
