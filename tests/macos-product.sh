# Invoked by run.sh selftest. Substitute local content for the network transport.
product_regression() {
    local source=https://docs.fortinet.com/product/example/7.0
    local doc=https://docs.fortinet.com/document/example/7.0/administration-guide
    local pdf=https://fortinetweb.s3.amazonaws.com/docs.fortinet.com/v2/attachments/test/FortiPAM-7.0-Administration_Guide.pdf
    local manifest="$RUNTIME/state/downloads.db" catalogue="$RUNTIME/state/catalogue.db"
    local etag=one body='%PDF-1.7 first' head_ok=yes first_name first_sha rc

    fetch_url() {
        case "$1" in
            "$source") cp "$ROOT/tests/fixtures/product.html" "$2" ;;
            https://docs.fortinet.com/document/*) cp "$ROOT/tests/fixtures/document.html" "$2" ;;
            https://fortinetweb.s3.amazonaws.com/*)
                if [[ ${4:-} == --head ]]; then
                    [[ $head_ok == yes ]] || return 22
                    {
                        printf 'HTTP/1.1 200 OK\r\n'
                        if [[ -n $etag ]]; then printf 'ETag: "%s"\r\n' "$etag"; fi
                        printf 'Content-Length: %s\r\n\r\n' "${#body}"
                    } > "$2"
                else
                    printf '%s' "$body" > "$2"
                fi ;;
            *) return 22 ;;
        esac
    }

    product_run inventory "$source" > "$WORK/result" || return 1
    grep -Fxq 'Documents discovered : 3' "$WORK/result" && grep -Fxq 'PDF targets resolved  : 3' "$WORK/result" || return 1
    [[ ! -s $manifest ]] && [[ $(grep -c '|AVAILABLE|' "$catalogue") == 3 ]] || return 1
    product_run download "$source" > "$WORK/result" || return 1
    grep -Fxq 'Downloaded/updated     : 1' "$WORK/result" && grep -Fxq 'Duplicate downloads avoided: 2' "$WORK/result" || return 1
    first_name=$(awk -F '|' 'NR == 1 { print $5 }' "$manifest")
    first_sha=$(awk -F '|' 'NR == 1 { print $10 }' "$catalogue")
    [[ -f "$RUNTIME/downloads/$(pdf_relative_path "$first_name")" ]] || return 1
    # Windows CRLF databases and backslash paths must be reusable directly.
    awk '{printf "%s\r\n",$0}' "$manifest" > "$WORK/windows.db" && mv "$WORK/windows.db" "$manifest" || return 1
    product_run check "$source" > "$WORK/result" && grep -Fxq 'Unchanged PDFs        : 3' "$WORK/result" || return 1

    etag=two body='%PDF-1.7 revised'
    pdf_process download "$source" "$doc" "$pdf" > "$WORK/result" || return 1
    [[ $VERSION_STATUS == UPDATED_IN_PLACE && $TRACK_STATUS == CHANGED && $PDF_RESULT == downloaded ]] || return 1
    [[ $PDF_LOCAL != "$first_name" && $PDF_SHA != "$first_sha" ]] && grep -Fq '|HISTORICAL|' "$catalogue" || return 1

    # A different URL and ETag can still identify the same content after hashing.
    etag=three
    pdf_process download "$source" "$doc-other" "${pdf%.pdf}-other.pdf" > "$WORK/result" || return 1
    [[ $PDF_RESULT == duplicate ]] || return 1

    # v0.0.7 used four fields and stored the remote basename in the download root.
    local legacy_doc="$doc-legacy" legacy_name=${pdf##*/}
    printf '%s' "$body" > "$RUNTIME/downloads/$legacy_name" || return 1
    printf '%s|%s|%s|%s\r\n' "$legacy_doc" "$pdf" "$legacy_name" "$etag" >> "$manifest" || return 1
    pdf_process check "$source" "$legacy_doc" "$pdf" > "$WORK/result" || return 1
    [[ $TRACK_STATUS == UNCHANGED && $PDF_LOCAL == "$legacy_name" ]] || return 1
    rm "$RUNTIME/downloads/$legacy_name" || return 1
    pdf_process download "$source" "$legacy_doc" "$pdf" > "$WORK/result" || return 1
    [[ $TRACK_STATUS == MISSING_LOCAL && $PDF_RESULT == duplicate ]] || return 1

    local camera=https://docs.fortinet.com/document/forticamera/latest/release-notes
    pdf_process inventory "$source" "$camera" "${pdf%/*}/FortiCamera-v2.2.3-Release_Notes.pdf" > "$WORK/result" || return 1
    grep -Fq '|forticamera|release-notes|latest|2.2.3|' "$catalogue" || return 1

    # Reject an HTML response served with a PDF-looking filename.
    etag=bad body='<html>service unavailable</html>'
    rc=0
    pdf_process download "$source" "$doc-bad" "${pdf%.pdf}-bad.pdf" > "$WORK/result" 2>&1 || rc=$?
    [[ $rc -ne 0 ]] && ! grep -Fq "$doc-bad|" "$manifest" || return 1

    # Identical ETag and length on unrelated URLs do not establish byte identity.
    local cache_doc="$doc-cache" cache_pdf="${pdf%.pdf}-cache.pdf" other_hash
    etag=shared body='%PDF-1.7 alpha'
    pdf_process download "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    other_hash=$PDF_SHA
    body='%PDF-1.7 bravo'
    pdf_process download "$source" "$doc-other-cache" "${pdf%.pdf}-other-cache.pdf" > "$WORK/result" || return 1
    [[ $PDF_RESULT == downloaded && $PDF_SHA != "$other_hash" ]] || return 1

    # Re-used ETag with a different size is a new observation. Loss of HEAD
    # during a later check must preserve the pending and historical revisions.
    body='%PDF-1.7 republished'
    pdf_process check "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    [[ $TRACK_STATUS == CHANGED && $PDF_RESULT == available ]] || return 1
    cp "$catalogue" "$WORK/pending" || return 1
    head_ok=no
    pdf_process check "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    cmp -s "$catalogue" "$WORK/pending" || return 1
    head_ok=yes
    pdf_process download "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    [[ $PDF_RESULT == downloaded && $PDF_SHA != "$other_hash" ]] || return 1
    awk -F '|' -v d="$cache_doc" -v h="$other_hash" '$1 == d && $10 == h && $14 == "HISTORICAL" {found=1} END {exit !found}' "$catalogue" || return 1

    # Metadata-less and weakly validated PDFs can change in place without changing size.
    local weak_doc="$doc-weak" weak_pdf="${pdf%.pdf}-weak.pdf"
    for etag in '' W/weak; do
        body='%PDF-1.7 value 1'
        pdf_process download "$source" "$weak_doc" "$weak_pdf" > "$WORK/result" || return 1
        other_hash=$PDF_SHA
        body='%PDF-1.7 value 2'
        pdf_process download "$source" "$weak_doc" "$weak_pdf" > "$WORK/result" || return 1
        [[ $TRACK_STATUS == CHANGED && $PDF_SHA != "$other_hash" ]] || return 1
        pdf_process download "$source" "$weak_doc" "$weak_pdf" > "$WORK/result" || return 1
        [[ $TRACK_STATUS == UNCHANGED && $PDF_RESULT == unchanged ]] || return 1
    done

    # Detect a modified local copy even when the server's validator has not changed.
    etag=shared body='%PDF-1.7 republished'
    pdf_process check "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    printf 'bad local copy' > "$RUNTIME/downloads/$(pdf_relative_path "$PDF_LOCAL")" || return 1
    pdf_process download "$source" "$cache_doc" "$cache_pdf" > "$WORK/result" || return 1
    [[ $TRACK_STATUS == MISSING_LOCAL ]] || return 1
    [[ $(cat "$RUNTIME/downloads/$(pdf_relative_path "$PDF_LOCAL")") == "$body" ]] || return 1
    printf '[PASS] Product discovery, PDF acquisition, Windows state, deduplication and revision history\n'
}
