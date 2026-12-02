# Shared product and Solution Hub PDF acquisition (sourced by run.sh).

pdf_url_allowed() {
    case "$1" in
        *'|'*|*'\'*|*[[:space:][:cntrl:]]*) return 1 ;;
        https://docs.fortinet.com/*|https://fortinetweb.s3.amazonaws.com/*|https://www.fortinet.com/*|https://fortinet.com/*) return 0 ;;
        *) return 1 ;;
    esac
}

pdf_resolve() {
    PDF_URL=
    [[ $1 == https://docs.fortinet.com/document/* ]] && pdf_url_allowed "$1" || return 1
    fetch_url "$1" "$WORK/pdf-document.html" || return 1
    # The shared parser returns 1 when the Fortinet reader link is absent.
    local status=0
    rm -f "$WORK/pdf-url" || return 1
    run_js fortinet-parser readerpdf "$WORK/pdf-document.html" "$WORK/pdf-url" || status=$?
    if [[ $status == 1 && -f $WORK/pdf-url && ! -s $WORK/pdf-url ]]; then
        return 10
    fi
    [[ $status == 0 ]] && IFS= read -r PDF_URL < "$WORK/pdf-url" || return 1
    PDF_URL=${PDF_URL%$'\r'}
    if ! pdf_url_allowed "$PDF_URL"; then
        printf '[FAIL] Unsupported reader PDF target on %s\n' "$1" >&2
        return 1
    fi
}

# Paths in the databases keep Windows separators. Convert only for file access.
pdf_relative_path() {
    local path=${1//\\//}
    case "/$path/" in
        *'//'*|*'/../'*|*'/./'*|*'|'*|*':'*|*[[:cntrl:]]*) return 1 ;;
    esac
    [[ $path != - ]] || return 1
    printf '%s\n' "$path"
}

pdf_sha256() {
    local digest
    digest=$(shasum -a 256 < "$1") || return 1
    digest=${digest%% *}
    [[ $digest =~ ^[0-9a-f]{64}$ ]] || return 1
    printf '%s\n' "$digest"
}

pdf_metadata() {
    local url=$1
    remote_etag=-
    remote_length=-
    # Some document servers do not implement HEAD. A GET is still possible.
    if fetch_url "$url" "$WORK/pdf.headers" 120 --head 2>/dev/null; then
        IFS='|' read -r remote_etag remote_length < <(awk '
            /^HTTP\// { etag = lengthHeader = "" }
            {
                sub(/\r$/, "")
                name = tolower($1)
                if (name == "etag:") {
                    sub(/^[^:]*:[[:space:]]*/, "")
                    gsub(/"/, "")
                    etag = ($0 ~ /[|[:cntrl:]]/ ? "" : $0)
                }
                if (name == "content-length:" && $2 ~ /^[0-9]+$/) {
                    lengthHeader = $2
                    sub(/^0+/, "", lengthHeader)
                    if (lengthHeader == "") lengthHeader = "0"
                }
            }
            END { print (etag ? etag : "-") "|" (lengthHeader != "" ? lengthHeader : "-") }
        ' "$WORK/pdf.headers")
    fi
}

# Return the current observation or the highest version classification for a new URL.
pdf_classify() {
    local previous previous_doc previous_url previous_name previous_etag previous_local
    local path identity known_sha known_length
    previous=$(DOC="$doc" awk -F '|' '
        { sub(/\r$/, "") }
        tolower($1) == tolower(ENVIRON["DOC"]) {print; exit}
    ' "$manifest") || return 1
    TRACK_STATUS=NEW
    if [[ -n $previous ]]; then
        IFS='|' read -r previous_doc previous_url previous_name previous_etag previous_local <<< "$previous"
        previous_local=${previous_local:-$previous_name}
        identity=$(DOC="$doc" PDF="$previous_url" ETAG="$previous_etag" PREV_LOCAL="$previous_local" awk -F '|' '
            tolower($1) == tolower(ENVIRON["DOC"]) && $6 == ENVIRON["PDF"] &&
                $13 == ENVIRON["PREV_LOCAL"] && ($8 == ENVIRON["ETAG"] || ENVIRON["ETAG"] == "-") {
                identity = tolower($10) "|" $9
                if ($14 == "CURRENT") exit
            }
            END { print identity }
        ' "$catalogue") || return 1
        IFS='|' read -r known_sha known_length <<< "$identity"
        if [[ $pdf != "$previous_url" || $name != "$previous_name" ||
              ( $remote_etag != - && $remote_etag != "$previous_etag" ) ||
              ( $remote_length != - && -n $known_length && $known_length != - && $known_length != "$remote_length" ) ]]; then
            TRACK_STATUS=CHANGED
        else
            TRACK_STATUS=MISSING_LOCAL
            if path=$(pdf_relative_path "$previous_local") && [[ -f $downloads/$path ]]; then
                tracked_sha=$(pdf_sha256 "$downloads/$path") || return 1
                if [[ ! $known_sha =~ ^[0-9a-f]{64}$ || $known_sha == "$tracked_sha" ]]; then
                    TRACK_STATUS=UNCHANGED
                    PDF_LOCAL=${path//\//\\}
                    # A weak or missing ETag cannot establish that the bytes are unchanged.
                    if [[ $remote_etag == - || $remote_etag == W/* || $remote_etag == w/* || ! $known_sha =~ ^[0-9a-f]{64}$ ]]; then
                        verify_body=1
                    fi
                fi
            fi
        fi
    fi
    VERSION_STATUS=$(DOC="$doc" PRODUCT="$product" FAMILY="$family" VERSION="$version" TRACK="$TRACK_STATUS" awk -F '|' '
        {
            if (tolower($2) == tolower(ENVIRON["PRODUCT"]) && tolower($3) == tolower(ENVIRON["FAMILY"])) {
                familySeen = 1
                if ($5 == ENVIRON["VERSION"]) versionSeen = 1
            }
            if (tolower($1) == tolower(ENVIRON["DOC"]) && ($14 == "CURRENT" || $14 == "AVAILABLE")) active = $14
        }
        END {
            if (active && ENVIRON["TRACK"] == "CHANGED") print "UPDATED_IN_PLACE"
            else if (active == "AVAILABLE") print "AVAILABLE_NOT_DOWNLOADED"
            else if (!active && !familySeen) print "NEW_DOCUMENT"
            else if (!active && !versionSeen) print "NEW_VERSION"
            else if (ENVIRON["TRACK"] == "CHANGED") print "UPDATED_IN_PLACE"
            else print "KNOWN_VERSION"
        }
    ' "$catalogue")
}

# Verify a candidate still exists before referring a second document to it.
pdf_find_duplicate() {
    local wanted_hash=$1 path stored expected actual candidates="$WORK/pdf-candidates"
    PDF="$pdf" ETAG="$remote_etag" SIZE="$remote_length" HASH="$wanted_hash" awk -F '|' '
        $13 != "-" {
            if (ENVIRON["HASH"] != "-") {
                if (tolower($10) == ENVIRON["HASH"]) print $13 "|" tolower($10)
            } else {
                sameURL = $6 == ENVIRON["PDF"]
                sameTag = ENVIRON["ETAG"] != "-" && ENVIRON["ETAG"] !~ /^[Ww]\// && $8 == ENVIRON["ETAG"]
                sameSize = $9 == ENVIRON["SIZE"]
                sizeMismatch = ENVIRON["SIZE"] != "-" && $9 != "-" && !sameSize
                # ETags are scoped to a URL. Cross-URL matches require a SHA-256.
                if (sameURL && sameTag && $14 == "CURRENT" && !sizeMismatch) print $13 "|" tolower($10)
            }
        }
    ' "$catalogue" > "$candidates" || return 2
    while IFS='|' read -r stored expected; do
        path=$(pdf_relative_path "$stored") || continue
        [[ -f $downloads/$path ]] || continue
        if [[ $wanted_hash == - && $remote_length != - && $(wc -c < "$downloads/$path" | tr -d ' ') != "$remote_length" ]]; then continue; fi
        actual=$(pdf_sha256 "$downloads/$path") || return 2
        [[ $expected == "$actual" ]] || continue
        PDF_SHA=$actual
        PDF_LOCAL=${path//\//\\}
        return 0
    done < "$candidates"
    return 1
}

pdf_store() {
    local candidate="$WORK/pdf-body" path existing stem ext rc
    fetch_url "$pdf" "$candidate" 1800 || return 1
    if ! LC_ALL=C head -c 5 "$candidate" | LC_ALL=C grep -q '^%PDF-'; then
        printf '[FAIL] Response is not a PDF: %s\n' "$pdf" >&2
        return 1
    fi
    if [[ $remote_length != - && $(wc -c < "$candidate" | tr -d ' ') != "$remote_length" ]]; then
        printf '[FAIL] PDF size changed during acquisition: %s\n' "$pdf" >&2
        return 1
    fi
    PDF_SHA=$(pdf_sha256 "$candidate") || return 1
    if [[ $TRACK_STATUS == UNCHANGED && $PDF_SHA == "$tracked_sha" ]]; then
        PDF_RESULT=unchanged
        return 0
    fi
    if pdf_find_duplicate "$PDF_SHA"; then
        PDF_RESULT=duplicate
        return 0
    else
        rc=$?
        [[ $rc == 1 ]] || return "$rc"
    fi
    mkdir -p "$downloads/$folder" || return 1
    stem=$name ext=
    if [[ $name == *.* ]]; then stem=${name%.*}; ext=".${name##*.}"; fi
    for path in "$folder/$name" "$folder/${stem}__${PDF_SHA:0:12}$ext" "$folder/${stem}__${PDF_SHA}$ext"; do
        if [[ -e $downloads/$path ]]; then
            existing=$(pdf_sha256 "$downloads/$path") || return 1
            [[ $existing == "$PDF_SHA" ]] || continue
            PDF_RESULT=duplicate
        else
            mv "$candidate" "$downloads/$path" || return 1
            PDF_RESULT=downloaded
        fi
        PDF_LOCAL=${path//\//\\}
        return 0
    done
    printf '[FAIL] All destination names contain different bytes: %s\n' "$name" >&2
    return 1
}

pdf_write_catalogue() {
    local status=$1 now row
    now=$(date -u '+%Y-%m-%dT%H:%M:%SZ') || return 1
    row="$doc|$product|$family|$source_version|$version|$pdf|$name|$remote_etag|$remote_length|$PDF_SHA|$now|$now|$PDF_LOCAL|$status|$source"
    # Preserve the dates and bytes of earlier revisions on a same-URL republish.
    ROW="$row" awk -F '|' '
        BEGIN { OFS = "|"; split(ENVIRON["ROW"], n, /\|/) }
        { sub(/\r$/, "") }
        tolower($1) != tolower(n[1]) { print; next }
        {
            sameBytes = n[10] != "-" && tolower($10) == n[10]
            sameRemote = n[6] == $6 && (n[8] == "-" || $8 == "-" || n[8] == $8) &&
                         (n[9] == "-" || $9 == "-" || n[9] == $9)
            if (sameBytes || ($14 == "AVAILABLE" && sameRemote)) {
                if (!firstSeen) firstSeen = $11
                if (sameRemote && n[8] == "-") n[8] = $8
                if (sameRemote && n[9] == "-") n[9] = $9
                next
            }
            if ($14 == "CURRENT" || $14 == "AVAILABLE") $14 = "HISTORICAL"
            print
        }
        END {
            if (firstSeen) n[11] = firstSeen
            for (i = 1; i <= 15; i++) printf "%s%s", n[i], (i == 15 ? "\n" : OFS)
        }
    ' "$catalogue" > "$WORK/catalogue.new" && mv "$WORK/catalogue.new" "$catalogue"
}

pdf_write_manifest() {
    local row="$doc|$pdf|$name|$remote_etag|$PDF_LOCAL"
    DOC="$doc" ROW="$row" awk -F '|' '
        { sub(/\r$/, "") }
        tolower($1) != tolower(ENVIRON["DOC"]) {print}
        END {print ENVIRON["ROW"]}
    ' "$manifest" > "$WORK/downloads.new" && mv "$WORK/downloads.new" "$manifest"
}

# MODE SOURCE DOCUMENT RESOLVED_PDF. Output globals are also used for source provenance.
pdf_process() {
    local mode=$1 source=$2 doc=$3 pdf=$4
    local downloads="$RUNTIME/downloads" manifest="$RUNTIME/state/downloads.db" catalogue="$RUNTIME/state/catalogue.db"
    local path name product source_version version family rest folder remote_etag remote_length rc
    local tracked_sha= verify_body=0
    PDF_SHA=- PDF_LOCAL=- PDF_RESULT=available
    pdf_url_allowed "$source" && pdf_url_allowed "$doc" && pdf_url_allowed "$pdf" || return 1

    path=${pdf%%[?#]*}
    name=${path##*/}
    if [[ $doc == https://docs.fortinet.com/document/* ]]; then
        path=${doc#https://docs.fortinet.com/document/}
        path=${path%%[?#]*}
        IFS=/ read -r product source_version family rest <<< "$path"
        [[ -n $product && -n $source_version && -n $family ]] || return 1
        version=$source_version
        if [[ $version == latest && "${name%.*}" =~ (^|[-_])[vV]?([0-9]+(\.[0-9]+)+)([-_]|$) ]]; then
            version=${BASH_REMATCH[2]}
        fi
        folder="products/$product/$version"
    else
        path=${source#https://docs.fortinet.com/}
        path=${path%%[?#]*}
        IFS=/ read -r product source_version rest <<< "$path"
        product="solution-$product"
        source_version=${source_version:-latest}
        version=$source_version
        family=${name%.*}
        folder="solution-hubs/${product#solution-}/$version"
    fi
    if [[ $source == https://docs.fortinet.com/ordering-guides ]]; then folder=ordering-guides; fi
    pdf_relative_path "$folder/$name" >/dev/null || return 1
    case "$name" in *['<>:"?*']*) return 1 ;; esac
    pdf_metadata "$pdf"
    pdf_classify || return 1
    if [[ $TRACK_STATUS == UNCHANGED ]]; then
        if [[ $verify_body == 1 && $mode == download ]]; then
            pdf_store || return 1
            if [[ $PDF_SHA == "$tracked_sha" ]]; then
                PDF_RESULT=unchanged
            else
                TRACK_STATUS=CHANGED
                VERSION_STATUS=UPDATED_IN_PLACE
            fi
        else
            PDF_SHA=$tracked_sha
            PDF_RESULT=unchanged
        fi
    elif pdf_find_duplicate -; then
        PDF_RESULT=duplicate
    else
        rc=$?
        [[ $rc == 1 ]] || return "$rc"
        if [[ $mode == download ]]; then pdf_store || return 1; fi
    fi
    # HEAD cannot authenticate unverified legacy local bytes, or dismiss a newer
    # pending revision if the server has stopped returning a strong validator.
    if [[ $PDF_RESULT == unchanged && $verify_body == 1 && $mode != download ]]; then
        if [[ $VERSION_STATUS == AVAILABLE_NOT_DOWNLOADED ]]; then
            PDF_RESULT=available PDF_SHA=- PDF_LOCAL=-
            TRACK_STATUS=CHANGED VERSION_STATUS=UPDATED_IN_PLACE
        fi
        printf '[%s][%s] %s (byte comparison requires download)\n' "$VERSION_STATUS" "$TRACK_STATUS" "$name"
        return 0
    fi
    printf '[%s][%s] %s\n       product=%s family=%s version=%s\n       %s\n' \
        "$VERSION_STATUS" "$TRACK_STATUS" "$name" "$product" "$family" "$version" "$pdf"
    if [[ $PDF_RESULT == available ]]; then
        pdf_write_catalogue AVAILABLE || return 1
    else
        pdf_write_catalogue CURRENT || return 1
        if [[ $PDF_RESULT != unchanged && ( $mode == download || ( $source != https://docs.fortinet.com/product/* && $PDF_RESULT == duplicate ) ) ]]; then
            pdf_write_manifest || return 1
        fi
        case "$PDF_RESULT" in
            downloaded) printf '[OK] Saved %s\n' "$PDF_LOCAL" ;;
            duplicate) printf '[DUPLICATE_CONTENT] Reusing %s\n' "$PDF_LOCAL" ;;
        esac
    fi
}
