#!/bin/bash
# Check the tools supplied by macOS and prepare this copy for use.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
root=$(cd -P -- "$(dirname -- "$0")" && pwd)
cd -- "$root"

fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

printf '%s\n' 'Fortinet Docs Downloader - installer/doctor'
[[ $(uname -s) == Darwin ]] || fail 'Run install.sh on macOS.'
for tool in bash curl osascript shasum tar ditto awk sed; do
  command -v "$tool" >/dev/null || fail "Missing macOS tool: $tool"
done

for file in VERSION scripts/{macos-host,fortinet-parser,corpus-layout,docs-index}.js \
    tests/fixtures/{product,document}.html; do
  [[ -s "$file" ]] || fail "Missing or empty application file: $file"
done
for file in {run,install,update}.sh scripts/{macos,product,pdf,solution,kb}.sh tests/macos-product.sh; do
  [[ -s "$file" ]] || fail "Missing or empty application file: $file"
  /bin/bash -n "$file" || fail "Bash syntax check failed: $file"
done

mkdir -p runtime/{downloads,temp,state,kb/articles}
for db in downloads catalogue sources kb kb-history; do
  file="runtime/state/$db.db"
  [[ ! -e "$file" || -f "$file" ]] || fail "Expected a state file: $file"
  : >> "$file"
done
printf '%s\n' '[PASS] Application files, macOS tools and runtime directories' 'Launch with ./run.sh'
