# Sourced by run.sh. PDF acquisition and catalogue updates are shared with products.

solution_record_source() {
    local source_url=$1 resource=$2 pdf=$3 sha=$4 filename=$5
    local db="$RUNTIME/state/sources.db" tmp="$WORK/sources.tmp"
    # Environment values preserve literal backslashes in Windows catalogue paths.
    SOURCE_URL="$source_url" RESOURCE="$resource" PDF="$pdf" SHA="$sha" \
    FILENAME="$filename" SEEN="$seen" awk -F '|' '
        BEGIN {
            OFS = "|"
            source = ENVIRON["SOURCE_URL"]; resource = ENVIRON["RESOURCE"]
            first = ENVIRON["SEEN"]
        }
        tolower($1) == tolower(source) && tolower($2) == tolower(resource) {
            first = $5
            next
        }
        { print }
        END {
            print source, resource, ENVIRON["PDF"], ENVIRON["SHA"], first, ENVIRON["SEEN"], ENVIRON["FILENAME"] "\r"
        }
    ' "$db" > "$tmp" && mv -f "$tmp" "$db"
}

solution_main() {
    local mode=${1:-} source_url=${2:-} parser=solution
    local total=0 resolved=0 no_pdf=0 existing=0 new_count=0 downloaded=0 duplicates=0 failed=0
    local type resource extra pdf rc seen
    local page="$WORK/solution.html" list="$WORK/solution-resources.txt"

    case "$mode" in
        hubs)
            [[ $# == 1 ]] || return 2
            fetch_url https://docs.fortinet.com/solution-hubs "$page" || return 3
            if ! run_js fortinet-parser hubs "$page" "$list"; then
                echo '[FAIL] Could not discover Solution Hub entries.' >&2
                return 4
            fi
            printf 'Fortinet Solution Hubs:\n'
            cat "$list"
            return
            ;;
        ordering-guides)
            mode=${2:-download}
            if [[ $# -gt 2 || ! "$mode" =~ ^(inventory|check|download)$ ]]; then
                echo 'Usage: run.sh ordering-guides [inventory|check|download]' >&2
                return 2
            fi
            source_url=https://docs.fortinet.com/ordering-guides
            parser=ordering-guides
            ;;
        inventory|check|download)
            if [[ $# != 2 || "$source_url" != https://docs.fortinet.com/?* || "$source_url" =~ [[:space:][:cntrl:]\|\\] ]]; then
                echo '[FAIL] Supply a Solution Hub URL on https://docs.fortinet.com/.' >&2
                return 2
            fi
            if [[ "${source_url%/}" == https://docs.fortinet.com/ordering-guides ]]; then
                parser=ordering-guides
                source_url=${source_url%/}
            fi
            ;;
        *) return 2 ;;
    esac

    seen=$(date -u '+%Y-%m-%dT%H:%M:%SZ') || return 1
    fetch_url "$source_url" "$page" || return 3
    if ! run_js fortinet-parser "$parser" "$page" "$list"; then
        echo '[FAIL] No supported Fortinet resources found on the page.' >&2
        return 4
    fi
    while IFS='|' read -r type resource extra; do
        resource=${resource%$'\r'}
        total=$((total + 1))
        printf '[INFO] %s: %s\n' "$total" "$resource"
        if [[ -n "$extra" || "$resource" =~ [[:space:][:cntrl:]\|\\] ]]; then
            failed=$((failed + 1))
            continue
        fi
        case "$type" in
            DOC)
                if pdf_resolve "$resource"; then
                    pdf=$PDF_URL
                else
                    rc=$?
                    if [[ $rc == 10 ]]; then
                        no_pdf=$((no_pdf + 1))
                    else
                        failed=$((failed + 1))
                    fi
                    continue
                fi
                ;;
            PDF) pdf=$resource ;;
            *) failed=$((failed + 1)); continue ;;
        esac
        resolved=$((resolved + 1))
        if ! pdf_process "$mode" "$source_url" "$resource" "$pdf"; then
            failed=$((failed + 1))
            continue
        fi
        case "$PDF_RESULT" in
            available) new_count=$((new_count + 1)) ;;
            downloaded) new_count=$((new_count + 1)); downloaded=$((downloaded + 1)) ;;
            unchanged|duplicate) existing=$((existing + 1)); duplicates=$((duplicates + 1)) ;;
            *) failed=$((failed + 1)); continue ;;
        esac
        solution_record_source "$source_url" "$resource" "$pdf" "$PDF_SHA" "$PDF_LOCAL" || return 6
    done < "$list"

    printf 'Resource index         : %s\nResources discovered   : %s\nPDF targets resolved   : %s\n' "$source_url" "$total" "$resolved"
    printf 'No PDF available       : %s\nExisting/de-duplicated : %s\nNew resources          : %s\n' "$no_pdf" "$existing" "$new_count"
    if [[ "$mode" == download ]]; then
        printf 'Downloaded             : %s\nDuplicate downloads avoided: %s\n' "$downloaded" "$duplicates"
    fi
    printf 'Warnings/failures      : %s\nSource provenance      : %s\n' "$failed" "$RUNTIME/state/sources.db"
    [[ $resolved -gt 0 ]] || return 5
    [[ $failed == 0 ]] || return 6
}
