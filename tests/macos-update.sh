#!/bin/bash
# From the repository root on macOS: /bin/bash tests/macos-update.sh
set -eu
set -o pipefail
root=$(cd -P -- "$(dirname -- "$0")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
sandbox=$(cd -P -- "$sandbox" && pwd)
installed="$sandbox/extracted copy"
release="$sandbox/package/docs-downloader-main"
archive="$sandbox/release.zip"
export DOCS_DOWNLOADER_UPDATE_URL="file://${archive// /%20}"

mkdir -p "$installed" "$release"
tar -cf - --exclude .git --exclude runtime -C "$root" . | tar -xf - -C "$installed"
ditto "$installed" "$release"
make_archive() {
  tar --format zip -cf "$archive" -C "$sandbox/package" docs-downloader-main
}

# Doctor initializes a fresh install and preserves an existing database.
"$installed/install.sh"
printf '%s\n' 'keep existing state' > "$installed/runtime/state/kb.db"
"$installed/install.sh"
[[ $(cat "$installed/runtime/state/kb.db") == 'keep existing state' ]]
[[ -f "$installed/runtime/state/kb-history.db" && -d "$installed/runtime/kb/articles" ]]

# Reconcile at the same version, keeping the local corpus and correcting bytes.
printf '%s\n' 'local application damage' >> "$installed/scripts/docs-index.js"
printf '%s\n' 'local notes' > "$installed/scripts/local-notes.txt"
printf '%s\n' '%PDF-1.4 legacy' > "$installed/runtime/downloads/old.pdf"
mkdir -p "$release/runtime" "$release/.git"
printf '%s\n' 'exclude me' > "$release/runtime/archive-only"
printf '%s\n' 'exclude me' > "$release/.git/HEAD"
make_archive
/bin/bash "$installed/run.sh" update
cmp "$release/scripts/docs-index.js" "$installed/scripts/docs-index.js"
[[ -f "$installed/runtime/downloads/unclassified/old.pdf" ]]
[[ $(cat "$installed/runtime/state/kb.db") == 'keep existing state' ]]
[[ -f "$installed/scripts/local-notes.txt" && ! -e "$installed/runtime/archive-only" && ! -e "$installed/.git" ]]

# A failed check after replacement must restore previous files and remove new ones.
cp "$installed/VERSION" "$sandbox/old-version"
printf '%s\n' '1.2.3' > "$release/VERSION"
printf '%s\n' 'release addition' > "$release/scripts/release-addition.txt"
printf '%s\n' '[[ ! -e "$root/fail-installed-check" ]]' >> "$release/install.sh"
touch "$installed/fail-installed-check"
make_archive
if "$installed/update.sh"; then
  printf '%s\n' 'Expected post-install check to fail.' >&2
  exit 1
fi
cmp "$sandbox/old-version" "$installed/VERSION"
cmp "$root/install.sh" "$installed/install.sh"
[[ ! -e "$installed/scripts/release-addition.txt" ]]
[[ $(cat "$installed/runtime/state/kb.db") == 'keep existing state' ]]

# A partial archive and a developer checkout are both detected before replacement.
rm "$release/scripts/fortinet-parser.js"
make_archive
if "$installed/update.sh"; then exit 1; fi
cmp "$sandbox/old-version" "$installed/VERSION"
mkdir "$installed/.git"
if "$installed/update.sh" > "$sandbox/checkout.log" 2>&1; then exit 1; fi
grep -q 'Git checkout' "$sandbox/checkout.log"
printf '%s\n' '[PASS] macOS offline install, update, corpus migration and rollback'
