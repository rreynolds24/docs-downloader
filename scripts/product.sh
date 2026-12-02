# Product-document commands for run.sh. pdf.sh supplies PDF and catalogue handling.

product_run() {
    local mode=$1 source=$2 doc rc
    local total=0 resolved=0 no_pdf=0 failed=0
    local new=0 changed=0 unchanged=0 missing=0 new_doc=0 new_version=0 updated=0 known=0 available=0
    local downloaded=0 skipped=0 duplicates=0
    if [[ $source != https://docs.fortinet.com/product/* ]] || ! pdf_url_allowed "$source"; then
        echo '[FAIL] Expected a Fortinet product documentation URL.' >&2
        return 2
    fi
    fetch_url "$source" "$WORK/product.html" || return 3
    if ! run_js fortinet-parser product "$WORK/product.html" "$WORK/documents" || [[ ! -s $WORK/documents ]]; then
        echo '[FAIL] No document links were discovered on the product page.' >&2
        return 4
    fi
    while IFS= read -r doc; do
        doc=${doc%$'\r'}
        total=$((total + 1))
        if pdf_resolve "$doc"; then
            resolved=$((resolved + 1))
        else
            rc=$?
            if [[ $rc == 10 ]]; then
                no_pdf=$((no_pdf + 1))
                printf '[INFO] No PDF available for %s\n' "$doc"
            else
                failed=$((failed + 1))
                printf '[WARN] Could not resolve %s\n' "$doc" >&2
            fi
            continue
        fi
        if ! pdf_process "$mode" "$source" "$doc" "$PDF_URL"; then
            failed=$((failed + 1))
            printf '[WARN] Could not process %s\n' "$doc" >&2
            continue
        fi
        case "$TRACK_STATUS" in
            NEW) new=$((new + 1)) ;;
            CHANGED) changed=$((changed + 1)) ;;
            UNCHANGED) unchanged=$((unchanged + 1)) ;;
            MISSING_LOCAL) missing=$((missing + 1)) ;;
        esac
        case "$VERSION_STATUS" in
            NEW_DOCUMENT) new_doc=$((new_doc + 1)) ;;
            NEW_VERSION) new_version=$((new_version + 1)) ;;
            UPDATED_IN_PLACE) updated=$((updated + 1)) ;;
            KNOWN_VERSION) known=$((known + 1)) ;;
            AVAILABLE_NOT_DOWNLOADED) available=$((available + 1)) ;;
        esac
        case "$PDF_RESULT" in
            duplicate) duplicates=$((duplicates + 1)) ;;
            downloaded) downloaded=$((downloaded + 1)) ;;
            unchanged) skipped=$((skipped + 1)) ;;
        esac
    done < "$WORK/documents"

    cat <<SUMMARY

Documents discovered : $total
PDF targets resolved  : $resolved
No PDF available      : $no_pdf

New documents         : $new_doc
New versions          : $new_version
Updated in place      : $updated
Known versions        : $known
Available/not local   : $available
Duplicate content     : $duplicates

New PDFs              : $new
Changed PDFs          : $changed
Unchanged PDFs        : $unchanged
Missing local PDFs    : $missing
SUMMARY
    if [[ $mode == download ]]; then
        printf 'Downloaded/updated     : %s\nUnchanged/skipped     : %s\nDuplicate downloads avoided: %s\n' \
            "$downloaded" "$skipped" "$duplicates"
    fi
    printf 'Warnings/failures     : %s\n' "$failed"
    [[ $resolved -gt 0 ]] || return 5
    [[ $failed -eq 0 ]] || return 6
}

product_selftest() (
    # Keep fixture data isolated from the operator's persistent catalogue.
    RUNTIME="$WORK/product-selftest"
    WORK="$RUNTIME/temp"
    mkdir -p "$WORK" "$RUNTIME/downloads" "$RUNTIME/state" || return 1
    touch "$RUNTIME/state/downloads.db" "$RUNTIME/state/catalogue.db" || return 1
    source "$ROOT/tests/macos-product.sh"
    product_regression
)
