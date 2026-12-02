#!/bin/bash
# Run on macOS with /bin/bash tests/macos-sources.sh; all responses are fixtures.
set -eu
set -o pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
RUNTIME="$tmp/copied runtime"
WORK="$RUNTIME/temp/work"
mkdir -p "$WORK"
source "$ROOT/scripts/macos.sh"
source "$ROOT/scripts/pdf.sh"
source "$ROOT/scripts/solution.sh"
source "$ROOT/scripts/kb.sh"
init_runtime

portal=https://docs.fortinet.com
community=https://community.fortinet.com
fixture_category="$community/fortigate-3"
direct=https://www.fortinet.com/content/dam/fortinet/a.pdf
body='article revision one'
modified='2026-01-01'
fetch_url() {
    local url=$1 output=$2
    case "$url" in
        "$portal/solution-hubs")
            echo '<a data-analytics="solution-hubs" href="/sdwan/8.0">Hub</a>' ;;
        "$portal/sdwan/8.0")
            printf '<a href="%s">First</a><a href="/document/fortipam/7.0/guide">Second</a>\n' "$direct" ;;
        "$portal/ordering-guides")
            printf '<a href="%s">Order</a><a href="https://other.example/else.pdf">Ignore</a>\n' "$direct" ;;
        "$portal/document/fortipam/7.0/guide")
            printf '<a id="reader-pdf" href="%s">Download</a>\n' "$direct" ;;
        "$direct")
            if [[ "${4:-}" == --head ]]; then
                printf 'HTTP/1.1 200 OK\r\nETag: "guide"\r\nContent-Length: 12\r\n\r\n'
            else
                printf 'pdf body\n' >> "$tmp/fetches"
                printf '%%PDF-1.7\nabc'
            fi ;;
        "$community/knowledge-base")
            printf '<article class="knowledge-base__card"><a class="card_url" href="%s"></a><h3>FortiGate</h3></article>' "$fixture_category" ;;
        "$community/sitemap.xml")
            printf '<sitemapindex><sitemap><loc>%s/sitemap-topics-1.xml</loc></sitemap></sitemapindex>' "$community" ;;
        "$community/sitemap-topics-1.xml")
            printf '<urlset><url><loc>%s/example-42</loc><lastmod>%s</lastmod></url><url><loc>%s/another-100</loc></url></urlset>' \
                "$fixture_category" "$modified" "$fixture_category" ;;
        "$fixture_category/example-42")
            echo 'kb body' >> "$tmp/fetches"
            printf '%s\n' "$body" ;;
        *) echo "Unexpected test URL $url" >&2; return 1 ;;
    esac > "$output"
}
: > "$tmp/fetches"
solution_main hubs > "$tmp/log"
grep -Fq "$portal/sdwan/8.0" "$tmp/log"
solution_main ordering-guides inventory > "$tmp/log"
grep -Fq 'Resources discovered   : 1' "$tmp/log"
[[ ! -s "$tmp/fetches" ]]
solution_main download "$portal/sdwan/8.0" > "$tmp/log"
grep -Fq 'Downloaded             : 1' "$tmp/log"
grep -Fq 'Duplicate downloads avoided: 1' "$tmp/log"
solution_main ordering-guides download > "$tmp/log"
[[ $(grep -c 'pdf body' "$tmp/fetches") == 1 ]]
[[ $(wc -l < "$RUNTIME/state/sources.db") -eq 3 ]]
[[ $(find "$RUNTIME/downloads" -name '*.pdf' | wc -l) -eq 1 ]]
grep -Fq 'solution-hubs\sdwan\8.0\a.pdf' "$RUNTIME/state/sources.db"

kb_main categories > "$tmp/log"
grep -Fq 'FortiGate' "$tmp/log"
kb_main inventory "$fixture_category" > "$tmp/log"
grep -Fq 'New articles            : 2' "$tmp/log"
kb_main sync "$fixture_category" 1 > "$tmp/log"
article="$RUNTIME/kb/articles/fortigate-3/article-42.html"
grep -Fqx "$body" "$article"
grep -Fq 'runtime\kb\articles\fortigate-3\article-42.html' "$RUNTIME/state/kb.db"
kb_main check "$fixture_category" 1 > "$tmp/log"
grep -Fq 'Unchanged articles      : 1' "$tmp/log"
[[ $(grep -c 'kb body' "$tmp/fetches") == 1 ]]
modified='2026-02-01'
kb_main sync "$fixture_category" 1 > "$tmp/log"
grep -Fq 'Metadata-only changes   : 1' "$tmp/log"
modified='2026-03-01'
prior_hash=$(pdf_sha256 "$article")
body='article revision two'
kb_main sync "$fixture_category" 1 > "$tmp/log"
grep -Fqx 'article revision one' "${article%.html}__${prior_hash:0:12}.html"
grep -Fqx "$body" "$article"
[[ $(wc -l < "$RUNTIME/state/kb-history.db") -eq 1 ]]
rm "$article"
kb_main sync "$fixture_category" 1 > "$tmp/log"
grep -Fq 'Missing local articles  : 1' "$tmp/log"
grep -Fqx "$body" "$article"
if kb_main sync "$fixture_category" invalid 2>/dev/null; then exit 1; fi
if kb_main sync "$community/../" 2>/dev/null; then exit 1; fi
printf '[PASS] Solution Hub, ordering guide, and Knowledge Base workflows\n'
