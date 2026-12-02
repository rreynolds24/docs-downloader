#!/bin/bash
# macOS companion to run.bat. Works with Apple's bundled Bash 3.2.
set -o pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
ROOT=$(cd -P -- "$(dirname -- "$0")" && pwd) || exit 1
RUNTIME="$ROOT/runtime"

usage() {
    cat <<'HELP'
Fortinet Docs Downloader for macOS
  ./run.sh [download|inventory|check] <Fortinet product or Solution Hub URL>
  ./run.sh inventory all
  ./run.sh hubs
  ./run.sh ordering-guides [inventory|check|download]
  ./run.sh kb categories
  ./run.sh kb <inventory|check|sync> <category URL> [article limit]
  ./run.sh docs products|status
  ./run.sh docs <index|check> [product]
  ./run.sh docs reconcile [--preview]
  ./run.sh doctor|selftest|update
Run without arguments for the interactive menu.
HELP
}

banner() {
    local version
    version=$(tr -d '\r\n' < "$ROOT/VERSION")
    cat <<BANNER

  ### ##### ###     ###################################################
 #### ##### ####    ##                                               ##
##### ##### #####   ## Welcome to the Fortinet Docs Downloader       ##
                    ##                                               ##
#####       #####   ###################################################
#####       #####   ##                                               ##
#####       #####   ## Discover, version and synchronize docs        ##
                    ## directly from docs.fortinet.com               ##
##### ##### #####   ## macOS native: inbox tools only                ##
 #### ##### ####    ## $(printf '%-45s' "v$version") ##
  ### ##### ###     ###################################################
BANNER
}

case "${1:-}" in
    -h|--help|help) usage; exit 0 ;;
esac
if [[ $(uname -s) != Darwin ]]; then
    printf '[FAIL] run.sh requires macOS. Windows users can launch run.bat.\n' >&2
    exit 1
fi

source "$ROOT/scripts/macos.sh" || exit 1

dispatch() (
    local mode=${1:-} url
    case "$mode" in
        update|doctor|selftest|hubs) [[ $# == 1 ]] || { usage >&2; return 2; } ;;
        docs) [[ $# -ge 2 && $# -le 3 ]] || { usage >&2; return 2; } ;;
        inventory|check|download) [[ $# == 2 ]] || { usage >&2; return 2; }; url=$2 ;;
        https://docs.fortinet.com/*) [[ $# == 1 ]] || { usage >&2; return 2; }; url=$1; mode=download ;;
        ordering-guides|kb) ;;
        *) usage >&2; return 2 ;;
    esac
    if [[ $mode == update ]]; then exec /bin/bash "$ROOT/update.sh"; fi
    if [[ $mode == doctor ]]; then banner; exec /bin/bash "$ROOT/install.sh"; fi

    begin_run || return 1
    if [[ $mode == inventory && $url == all ]]; then
        run_js docs-index inventory-all "$RUNTIME"
        return $?
    fi
    if [[ $mode == docs ]]; then
        case "$2" in
            products|status) [[ $# == 2 ]] || { usage >&2; return 2; } ;;
        esac
        run_js docs-index "$2" "$RUNTIME" "${3:-}"
        return $?
    fi
    source "$ROOT/scripts/pdf.sh" || return 1
    case "$mode" in
        kb) source "$ROOT/scripts/kb.sh" || return 1; shift; kb_main "$@" ;;
        selftest) source "$ROOT/scripts/product.sh" || return 1; product_selftest ;;
        hubs|ordering-guides) source "$ROOT/scripts/solution.sh" || return 1; solution_main "$@" ;;
        *)
            case "$url" in
                https://docs.fortinet.com/product/*)
                    source "$ROOT/scripts/product.sh" || return 1
                    product_run "$mode" "$url" ;;
                https://docs.fortinet.com/*)
                    source "$ROOT/scripts/solution.sh" || return 1
                    solution_main "$mode" "$url" ;;
                *) printf '[FAIL] Expected a URL under https://docs.fortinet.com/\n' >&2; return 2 ;;
            esac ;;
    esac
)

if [[ $# -gt 0 ]]; then
    dispatch "$@"
    exit $?
fi

banner
while true; do
    printf '\n  1. Download PDFs\n  2. Inventory documents\n  3. Check for changes\n  4. Doctor\n  5. Exit\n  6. Inventory all products in the Fortinet catalogue\nSelect an option: '
    IFS= read -r choice || exit 0
    case "$choice" in
        1) mode=download ;;
        2) mode=inventory ;;
        3) mode=check ;;
        4) dispatch doctor; continue ;;
        5) exit 0 ;;
        6) dispatch inventory all; continue ;;
        *) continue ;;
    esac
    printf 'Fortinet product or Solution Hub URL: '
    IFS= read -r url || exit 0
    dispatch "$mode" "$url"
done
