#!/bin/bash
# From the repository root on macOS: /bin/bash tests/macos-migration.sh
set -eu
set -o pipefail
ROOT=$(cd -P -- "$(dirname -- "$0")/.." && pwd)
source "$ROOT/scripts/macos.sh"
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
rt="$sandbox/legacy runtime"
mkdir -p "$rt"/{downloads/unclassified,state,temp}
doc='https://docs.fortinet.com/document/fortipam/7.0/admin'
printf '%s\r\n' "$doc|fortipam|admin|7.0|7.0|url|p.pdf|-|-|-|first|last|p.pdf|CURRENT|source" > "$rt/state/catalogue.db"
cp "$rt/state/catalogue.db" "$sandbox/prior-catalogue"
printf '%s' 'source PDF' > "$rt/downloads/p.pdf"
printf '%s' 'orphan PDF' > "$rt/downloads/orphan.pdf"

# Never consume a prior interrupted transaction, even if it is empty.
txn="$rt/temp/layout-v2-migration"
mkdir "$txn"
if run_js corpus-layout migrate "$rt"; then exit 1; fi
[[ -d "$txn" && -f "$rt/downloads/p.pdf" ]]
rmdir "$txn"

# Rejected destinations leave a retryable installation.
printf '%s' 'keep this' > "$rt/downloads/unclassified/orphan.pdf"
if run_js corpus-layout migrate "$rt"; then exit 1; fi
[[ ! -e "$txn" && $(cat "$rt/downloads/unclassified/orphan.pdf") == 'keep this' ]]
rm "$rt/downloads/unclassified/orphan.pdf"

# Shared Windows keys cannot distinguish two PDF names that differ only in case.
if [[ ! -e "$rt/downloads/P.PDF" ]]; then
  printf '%s' 'distinct second PDF' > "$rt/downloads/P.PDF"
  if run_js corpus-layout migrate "$rt"; then exit 1; fi
  [[ -f "$rt/downloads/p.pdf" && ! -e "$txn" ]]
  rm "$rt/downloads/P.PDF"
fi

# Force an error committing the final marker. Existing bytes and absent DBs
# must both be restored after PDFs and preceding databases have been moved.
mkdir "$rt/state/corpus-layout-v2.ok"
if run_js corpus-layout migrate "$rt"; then exit 1; fi
cmp "$sandbox/prior-catalogue" "$rt/state/catalogue.db"
[[ $(cat "$rt/downloads/p.pdf") == 'source PDF' && $(cat "$rt/downloads/orphan.pdf") == 'orphan PDF' ]]
[[ ! -e "$rt/state/downloads.db" && ! -e "$rt/state/sources.db" && ! -e "$txn" ]]
rmdir "$rt/state/corpus-layout-v2.ok"

# An unrelated database already written by Windows must retain byte-for-byte
# CRLF line endings both on the first successful migration and on a repeat.
printf '%s\r\n' "$doc|url|other.pdf|-|products\fortipam\7.0\other.pdf" > "$rt/state/downloads.db"
cp "$rt/state/downloads.db" "$sandbox/unchanged"
run_js corpus-layout migrate "$rt"
grep -Fq 'products\fortipam\7.0\p.pdf' "$rt/state/catalogue.db"
[[ -f "$rt/downloads/products/fortipam/7.0/p.pdf" && -f "$rt/downloads/unclassified/orphan.pdf" ]]
run_js corpus-layout migrate "$rt"
cmp "$rt/state/downloads.db" "$sandbox/unchanged"
printf '%s\n' '[PASS] Legacy migration rollback, retry and unchanged Windows state'
