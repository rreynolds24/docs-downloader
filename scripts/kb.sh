# Sourced by run.sh. State rows retain the Windows runtime-relative path format.

kb_prepare_row() {
    # Stage the replacement before changing the current article on disk.
    KEY="$url" awk -F '|' 'tolower($1) != tolower(ENVIRON["KEY"])' "$db" > "$WORK/kb-next.db" &&
        printf '%s|%s|%s|%s|%s|%s|%s|CURRENT\r\n' \
            "$url" "$slug" "$lastmod" "$new_hash" "$first_seen" "$seen" "$relative" >> "$WORK/kb-next.db"
}

kb_archive() {
    local hash=$1 history_name history_file historical
    history_name="${filename%.html}__${hash:0:12}.html"
    history_file="$articles/$history_name"
    historical="runtime\\kb\\articles\\$slug\\$history_name"
    if [[ -e "$history_file" ]]; then
        [[ "$(pdf_sha256 "$history_file")" == "$hash" ]] || return 1
    else
        cp -p "$article" "$WORK/kb-prior.html" && mv "$WORK/kb-prior.html" "$history_file" || return 1
    fi
    # A retry after an interrupted publication may have already archived this row.
    if ! KEY="$url" HASH="$hash" PRIOR="$prior_mod" awk -F '|' '
            $1 == ENVIRON["KEY"] && $3 == ENVIRON["PRIOR"] && tolower($4) == ENVIRON["HASH"] { found=1; exit }
            END { exit !found }
        ' "$history"; then
        printf '%s|%s|%s|%s|%s|%s|%s|HISTORICAL\r\n' \
            "$url" "$slug" "$prior_mod" "$hash" "$first_seen" "$seen" "$historical" >> "$history" || return 1
    fi
}

kb_sync_article() {
    local new_hash local_hash='' first_seen=${prior_first:--}
    [[ "$first_seen" != '-' ]] || first_seen=$seen
    fetch_url "$url" "$WORK/kb-article.html" 180 || return 1
    [[ -s "$WORK/kb-article.html" ]] || return 1
    new_hash=$(pdf_sha256 "$WORK/kb-article.html") || return 1
    kb_prepare_row || return 1

    if [[ -f "$article" ]]; then
        local_hash=$(pdf_sha256 "$article") || return 1
        if [[ "$local_hash" == "$new_hash" ]]; then
            mv -f "$WORK/kb-next.db" "$db" || return 1
            same=$((same + 1))
            return 0
        fi
        if [[ "$status" == NEW ]]; then
            echo "[WARN] An untracked file already exists at $article." >&2
            return 1
        fi
        if [[ "$prior_sha" != '-' && "$prior_sha" != "$local_hash" ]]; then
            echo "[WARN] Local article has been modified since its last sync: $article" >&2
            return 1
        fi
        kb_archive "$local_hash" || return 1
    fi
    mv -f "$WORK/kb-article.html" "$article" && mv -f "$WORK/kb-next.db" "$db" || return 1
    downloaded=$((downloaded + 1))
    printf '[OK] Saved %s\n' "$filename"
}

kb_main() {
    local action=${1:-} category=${2:-} limit=${3:-0} community=https://community.fortinet.com
    local db="$RUNTIME/state/kb.db" history="$RUNTIME/state/kb-history.db"
    local slug articles map url lastmod id prior_mod prior_sha prior_first prior_path
    local filename article relative status seen category_prefix
    local total=0 new=0 changed=0 unchanged=0 missing=0 downloaded=0 same=0 failed=0

    case "$action" in
        categories)
            [[ $# == 1 ]] || return 2
            fetch_url "$community/knowledge-base" "$WORK/kb-root.html" || return 3
            if ! run_js fortinet-parser kb-categories "$WORK/kb-root.html" "$WORK/kb-categories"; then
                echo '[FAIL] Could not discover Knowledge Base categories.' >&2
                return 4
            fi
            echo 'Fortinet Knowledge Base categories:'
            awk -F '|' '{ sub(/\r$/, ""); print "  " $1 "  -  " $2 }' "$WORK/kb-categories"
            return
            ;;
        inventory|check|sync)
            if [[ $# -lt 2 || $# -gt 3 || ! "$limit" =~ ^[0-9]+$ || "$category" != "$community/"* ]]; then
                echo 'Usage: run.sh kb {inventory|check|sync} https://community.fortinet.com/<category> [numeric-limit]' >&2
                return 2
            fi
            slug=${category#"$community/"}
            slug=${slug%%[/?#]*}
            if [[ ! "$slug" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
                echo '[FAIL] Supply a specific Knowledge Base category.' >&2
                return 2
            fi
            ;;
        *) echo 'Usage: run.sh kb {categories|inventory|check|sync}' >&2; return 2 ;;
    esac

    articles="$RUNTIME/kb/articles/$slug"
    category_prefix="runtime/kb/articles/$slug/"
    mkdir -p "$articles" || return 1
    seen=$(date -u '+%Y-%m-%dT%H:%M:%SZ') || return 1
    fetch_url "$community/sitemap.xml" "$WORK/kb-index.xml" || return 3
    if ! run_js fortinet-parser sitemap-index "$WORK/kb-index.xml" "$WORK/kb-maps"; then
        echo '[FAIL] Could not discover Community topic sitemaps.' >&2
        return 4
    fi
    : > "$WORK/kb-articles" || return 1
    while IFS= read -r map; do
        map=${map%$'\r'}
        if [[ "$map" != "$community/"* || "$map" =~ [[:space:][:cntrl:]\|\\] ]]; then
            echo '[FAIL] Unexpected topic sitemap URL.' >&2
            return 5
        fi
        fetch_url "$map" "$WORK/kb-topics.xml" 180 || return 5
        rm -f "$WORK/kb-matches" || return 1
        if run_js fortinet-parser sitemap "$WORK/kb-topics.xml" "$WORK/kb-matches" "/$slug/"; then
            cat "$WORK/kb-matches" >> "$WORK/kb-articles" || return 1
        elif [[ ! -f "$WORK/kb-matches" || -s "$WORK/kb-matches" ]]; then
            # An empty parser output is expected for topic maps containing other categories.
            return 5
        fi
    done < "$WORK/kb-maps"
    if [[ ! -s "$WORK/kb-articles" ]]; then
        echo "[FAIL] No Knowledge Base articles discovered for $slug." >&2
        return 6
    fi

    # Join previous state once, even for a full inventory of thousands of articles.
    awk -F '|' -v limit="$limit" '
        BEGIN { OFS="|" }
        { sub(/\r$/, ""); key=tolower($1) }
        FILENAME == ARGV[1] { prior[key]=$3 "|" tolower($4) "|" $5 "|" $7; next }
        !seen[key]++ {
            print $0, ((key in prior) ? prior[key] : "-|-|-|-")
            if (limit > 0 && ++count >= limit) exit
        }
    ' "$db" "$WORK/kb-articles" > "$WORK/kb-worklist" || return 1

    while IFS='|' read -r url lastmod id prior_mod prior_sha prior_first prior_path; do
        total=$((total + 1))
        if [[ "$url" != "$community/"* || "$url" != *"/$slug/"* || "$url" =~ [[:space:][:cntrl:]\|\\] ||
                "$lastmod" =~ [[:cntrl:]\|] || ! "$id" =~ ^([0-9]+|-)$ ]]; then
            echo '[WARN] Invalid Knowledge Base article record.' >&2
            failed=$((failed + 1))
            continue
        fi
        if [[ "$prior_path" == '-' ]]; then
            # Numeric article IDs are the normal case. A URL hash provides a stable
            # fallback when a sitemap entry has no ID, even if its position changes.
            if [[ "$id" == '-' ]]; then
                id=$(printf '%s' "$url" | shasum -a 256) || return 1
                id=${id%% *}
            fi
            filename="article-$id.html"
            status=NEW
        else
            prior_path=${prior_path//\\//}
            filename=${prior_path#"$category_prefix"}
            if [[ "$prior_path" != "$category_prefix"* || ! "$filename" =~ ^article-[0-9a-fA-F]+\.html$ ]]; then
                echo '[WARN] Invalid local path in kb.db.' >&2
                failed=$((failed + 1))
                continue
            fi
            if [[ ! -f "$articles/$filename" ]]; then
                status=MISSING_LOCAL
            elif [[ "$lastmod" != '-' && "$prior_mod" != '-' && "$lastmod" != "$prior_mod" ]]; then
                status=CHANGED
            else
                status=UNCHANGED
            fi
        fi
        article="$articles/$filename"
        relative="runtime\\kb\\articles\\$slug\\$filename"
        case "$status" in
            NEW) new=$((new + 1)) ;;
            CHANGED) changed=$((changed + 1)) ;;
            MISSING_LOCAL) missing=$((missing + 1)) ;;
            UNCHANGED) unchanged=$((unchanged + 1)) ;;
        esac
        if [[ "$action" == inventory || "$status" != UNCHANGED ]]; then
            printf '[%s] %s\n' "$status" "$url"
        fi
        if [[ "$action" == sync && "$status" != UNCHANGED ]]; then
            if ! kb_sync_article; then
                echo "[WARN] Could not synchronize $url." >&2
                failed=$((failed + 1))
            fi
        fi
    done < "$WORK/kb-worklist"

    printf 'KB category             : %s\nArticles discovered     : %s\n' "$slug" "$total"
    printf 'New articles            : %s\nChanged articles        : %s\n' "$new" "$changed"
    printf 'Unchanged articles      : %s\nMissing local articles  : %s\n' "$unchanged" "$missing"
    if [[ "$action" == sync ]]; then
        printf 'Downloaded/updated      : %s\nMetadata-only changes   : %s\n' "$downloaded" "$same"
    fi
    printf 'Warnings/failures       : %s\nKB corpus directory     : %s\n' "$failed" "$articles"
    [[ $failed == 0 ]] || return 7
}
