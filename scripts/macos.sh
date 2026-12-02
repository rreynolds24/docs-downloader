# Common macOS shell functions. Callers supply the absolute application ROOT.
run_js() {
    local script=$1
    shift
    case "$script" in
        fortinet-parser|corpus-layout|docs-index) ;;
        *) printf 'Unknown script: %s\n' "$script" >&2; return 2 ;;
    esac
    # osascript reads only these bundled sources. All operator input is argv.
    /bin/cat "$ROOT/scripts/$script.js" "$ROOT/scripts/macos-host.js" |
        DOCS_DOWNLOADER_WORK="${WORK:-}" /usr/bin/osascript -l JavaScript - "$@"
}

fetch_url() {
    local url=$1 output=$2 timeout=${3:-120}
    local -a flags=(--globoff)
    if [ "${4:-}" = --head ]; then flags+=(--head); fi
    /usr/bin/curl --disable --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time "$timeout" \
        "${flags[@]}" --output "$output" -- "$url"
}

end_run() {
    if [ -n "${WORK:-}" ]; then rm -rf -- "$WORK"; fi
    rm -f -- "$RUN_LOCK/pid"
    rmdir -- "$RUN_LOCK"
}

init_runtime() {
    local db
    mkdir -p "$RUNTIME/temp" "$RUNTIME/downloads" "$RUNTIME/state" "$RUNTIME/kb/articles" || return 1
    for db in downloads catalogue sources kb kb-history; do
        : >> "$RUNTIME/state/$db.db" || return 1
    done
}

begin_run() {
    RUNTIME="$ROOT/runtime"
    RUN_LOCK="$RUNTIME/temp/macos.lock"
    mkdir -p "$RUNTIME/temp" || return 1
    if ! mkdir "$RUN_LOCK" 2>/dev/null; then
        printf '[FAIL] Another command owns %s. After an interrupted run, verify the recorded PID has exited before removing the lock.\n' "$RUN_LOCK" >&2
        return 1
    fi
    WORK=
    trap end_run EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    printf '%s\n' "$$" > "$RUN_LOCK/pid" || return 1
    WORK=$(mktemp -d "$RUNTIME/temp/run.XXXXXXXX") || return 1
    init_runtime
}
