#!/bin/bash
# Reconcile an extracted release with the upstream ZIP, retaining the local corpus.
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
set -o pipefail
ROOT=$(cd -P -- "$(dirname -- "$0")" && pwd)
RUNTIME="$ROOT/runtime"

fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

# A ZIP overlay would silently replace work on the current Git branch.
if [[ -e "$ROOT/.git" || -L "$ROOT/.git" ]]; then
  fail 'This is a Git checkout. Use Git to update the current branch. ZIP self-update is for extracted releases.'
fi
source "$ROOT/scripts/macos.sh"
begin_run

url=${DOCS_DOWNLOADER_UPDATE_URL:-https://github.com/rreynolds24/docs-downloader/archive/refs/heads/main.zip}
printf '%s\n' '[INFO] Fetching release archive...'
curl --disable --globoff --fail --silent --show-error --location --proto '=https,file' --proto-redir '=https' \
  --connect-timeout 20 --max-time 180 -o "$WORK/release.zip" -- "$url"
mkdir "$WORK/extract" "$WORK/new"
tar -xf "$WORK/release.zip" -C "$WORK/extract"

# GitHub source archives contain one top-level directory.
roots=("$WORK/extract"/*)
[[ ${#roots[@]} == 1 && -d "${roots[0]}" ]] || fail 'Expected one release directory in the archive.'
release=${roots[0]}
[[ -z $(find "$release" ! -type f ! -type d -print) ]] || fail 'Release contains a link or special file.'
[[ -s "$release/install.sh" && -s "$release/run.sh" && -s "$release/VERSION" ]] || fail 'Missing macOS release files.'
/bin/bash "$release/install.sh"
version=$(tr -d '\r\n' < "$release/VERSION")
printf '[INFO] Reconciling application files for v%s...\n' "$version"

# Preserve unknown local files in application directories. Never import runtime/
# or .git from a package. All copies are staged before any live file changes.
entries=()
for entry in {run,install,update}.sh {run,install,update,docs-downloader,kb-downloader,solution-downloader}.bat \
    VERSION scripts tests docs README.md AGENTS.md .github .gitignore .gitattributes; do
  [[ -e "$release/$entry" ]] || continue
  live="$ROOT/$entry"
  staged="$WORK/new/$entry"
  if [[ -e "$live" || -L "$live" ]]; then
    [[ -z $(find "$live" ! -type f ! -type d -print) ]] || fail "Link or special file in managed path: $entry"
    if [[ -d "$release/$entry" ]]; then
      [[ -d "$live" ]] || fail "Expected a directory: $entry"
      ditto "$live" "$staged"
    else
      [[ -f "$live" ]] || fail "Expected a regular file: $entry"
    fi
  fi
  ditto "$release/$entry" "$staged"
  entries+=("$entry")
done
(cd "$release" && find "${entries[@]}" -type f -print0) > "$WORK/files"
# Some ZIP extractors strip execute bits. The public launchers are executable.
chmod +x "$WORK/new/"{run,install,update}.sh

# Use a separate backup outside WORK so a failed rollback can be recovered even
# after begin_run cleans up the transient download/extraction directory.
apply_update() (
  backup=$(mktemp -d "$RUNTIME/temp/update-backup.XXXXXX")
  replacements=()
  rollback() {
    local status=$? entry index restored=1
    trap - EXIT HUP INT TERM
    if (( status != 0 )); then
      set +e
      for ((index=${#replacements[@]}-1; index>=0; index--)); do
        entry=${replacements[index]}
        # Missing staged path means its rename to the live tree completed.
        if [[ ! -e "$WORK/new/$entry" && -e "$ROOT/$entry" ]]; then
          mv "$ROOT/$entry" "$WORK/new/$entry" || { restored=0; continue; }
        fi
        if [[ -e "$backup/$entry" ]]; then
          mv "$backup/$entry" "$ROOT/$entry" || restored=0
        fi
      done
      if (( ! restored )); then
        printf '[FAIL] Restore the previous application files from %s\n' "$backup" >&2
        exit 1
      fi
      printf '%s\n' '[FAIL] Update failed. Previous application files restored.' >&2
    fi
    rm -rf -- "$backup"
    exit "$status"
  }
  trap rollback EXIT
  trap 'exit 1' HUP INT TERM
  for entry in "${entries[@]}"; do
    replacements+=("$entry")
    if [[ -e "$ROOT/$entry" ]]; then
      mv "$ROOT/$entry" "$backup/$entry"
    fi
    mv "$WORK/new/$entry" "$ROOT/$entry"
  done
  while IFS= read -r -d '' file; do
    cmp -s "$release/$file" "$ROOT/$file" || fail "Release verification failed: $file"
  done < "$WORK/files"
  /bin/bash "$ROOT/install.sh"
  # Load the installed version's runner after replacing the scripts directory.
  source "$ROOT/scripts/macos.sh"
  run_js corpus-layout migrate "$RUNTIME"
)

apply_update
printf '[PASS] Updated Fortinet Docs Downloader to v%s.\n' "$version"
