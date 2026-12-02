# Fortinet Docs Downloader

Discover and download Fortinet product guides, Solution Hub resources, ordering guides, and Knowledge Base articles on Windows and macOS.

## Start on macOS

Extract the GitHub ZIP or clone the repository. In Terminal, change to the extracted folder and run the following commands. The installer checks the tools shipped with macOS and prepares the local `runtime/` directory.

```bash
./install.sh
./run.sh selftest
./run.sh inventory https://docs.fortinet.com/product/fortipam/7.0
```

Use `download` in place of `inventory` to save the PDFs. Run `./run.sh` for the menu or `./run.sh --help` for all commands. The Windows examples below also work on macOS by replacing `run.bat` with `./run.sh`. If a copied folder has lost its executable bits, invoke the launchers with `/bin/bash`, for example `/bin/bash run.sh doctor`.

The macOS CLI uses Apple's Bash, curl, shasum, and JavaScript for Automation. It requires no Homebrew, Node.js, or administrator access. To move a corpus, close the downloader and copy the entire `runtime/` directory, including its state files and downloads. Use `./run.sh update` for an extracted ZIP installation and your usual Git workflow for a clone.

## Inventory every product in v0.0.21

Run one command from the extracted application folder, or choose **6. Inventory all products** from the menu.

| Windows | macOS |
| --- | --- |
| `run.bat inventory all` | `./run.sh inventory all` |

Each run discovers the product list from the live Fortinet catalogue. It visits each product landing page and the documents linked there. Products can share a guide. The indexer fetches that reader once and records it under each product that lists it. It reads PDF addresses from reader pages and attachment listings. Inventory requires internet access and can take a while.

Three UTF-8 files in `runtime/state/` let you inspect the results:

| File | Contents |
| --- | --- |
| `product-inventory.tsv` | A row for every discovered product, with its status and counts of document links, indexed documents, PDF links, and failures. |
| `product-documents.tsv` | The current scan's product-to-document links, titles, and PDF addresses. Documents without a PDF have an empty PDF field. |
| `docs-index.db` | The cumulative document metadata index used by `docs status` and `docs reconcile --preview`. Earlier entries survive temporary failures. |

Progress is saved after each product. `PENDING` marks products still to visit. `NO_DOCUMENT_LINKS` identifies a recognized product page with no supported document links. `PARTIAL` or `FAILED` identifies incomplete coverage, and `UNRESOLVED` preserves a document link whose reader could not be indexed. An incomplete run returns exit code 3. Rerun the same command to refresh the reports against the current catalogue. If Windows reports an index workspace left by an interrupted scan, confirm the earlier indexer has exited before removing `runtime/temp/docs-index-work/`.

The inventory covers the documents exposed by each product's landing page. Historical branches accessible only through separate version tabs are outside its scope. PDF downloads still use the individual product URL.

## Windows release history

**0.0.20 recovery:** Restores the 0.0.18 download paths and withdraws the 0.0.19 Workspace Security adapter. The original built-in Windows Script Host use was already present in 0.0.18; this release adds no executable or script invocation. One comment-only file allows the 0.0.19 updater to accept the recovery ZIP. It is never invoked. Do not disable or exempt endpoint protection. If your organisation blocks an update or the existing Windows Script Host dependency, use its approved incident and software distribution process. Back up `runtime\` before recovery and retain existing vendor snapshots as data.


### Historical Windows validation

The core workflow is validated end to end on both:

- GitHub Actions running Windows Server 2025 with the real `cmd.exe` Batch implementation.
- The target restricted Windows workstation.

For the live FortiPAM 7.0 test page:

```text
https://docs.fortinet.com/product/fortipam/7.0
```

the validated result is:

```text
Documents discovered : 6
PDF targets resolved  : 6
Warnings/failures     : 0
```

All six PDFs were also downloaded successfully.

## Windows restricted workstation design

The supported runtime path uses only Windows inbox tooling:

- `cmd.exe`
- `curl.exe`
- `findstr.exe`
- standard Batch built-ins

There is no PowerShell, Git, Python, Node.js, package manager, custom executable, admin-rights requirement, or registry modification in the supported path.

Internet access is used only for the tool's declared function: retrieving Fortinet documentation pages and PDF attachments.

## Install on Windows

Download the repository ZIP from GitHub, extract it, and run:

```bat
install.bat
```

The installer performs capability checks and creates the local runtime directories. It does not download dependencies.

## Usage

Start the interactive menu:

```bat
run.bat
```

Or use the command form directly.

Inventory a product/version without downloading:

```bat
run.bat inventory https://docs.fortinet.com/product/fortipam/7.0
```

Download all PDFs exposed by that product/version page:

```bat
run.bat download https://docs.fortinet.com/product/fortipam/7.0
```

Run the environment check:

```bat
run.bat doctor
```

Run the parser regression test:

```bat
run.bat selftest
```

## Output

Downloaded PDFs are written beneath an organized corpus root:

```text
runtime\downloads\
  products\<product>\<version>\
  solution-hubs\<solution>\<version>\
  ordering-guides\
```

The catalogue remains authoritative for SHA-256 content identity. If the same PDF is referenced by multiple sources, the existing physical file is reused rather than duplicated merely to populate another folder.

For FortiPAM 7.0, the live validation resolved and downloaded:

```text
FortiPAM-7.0.0-Getting_Started.pdf
FortiPAM-7.0.0-Administration_Guide.pdf
FortiPAM-7.0.0-Release-Notes.pdf
FortiPAM-7.0.0-Ports.pdf
FortiPAM-7.0.0-Examples.pdf
FortiPAM-7.0.0-Best_Practices.pdf
```

## How discovery works

The downloader follows the same server-rendered HTML path used by the Fortinet Document Library:

```text
product/version page
  -> discover <a href="/document/..."> links
  -> fetch each document page
  -> locate id="reader-pdf"
  -> resolve the direct HTTPS PDF attachment
  -> optionally download with curl.exe
```

The parser deliberately targets Fortinet's current document markup rather than attempting to be a general HTML parser.

## Validation

Every parser change is now gated by a Windows GitHub Actions workflow that runs:

1. `install.bat`
2. `run.bat doctor`
3. `run.bat selftest`
4. live FortiPAM 7.0 inventory
5. live FortiPAM 7.0 PDF download
6. non-empty PDF verification

The v0.0.4 validation run passed all of those stages before the working implementation was merged. v0.0.5 contains only documentation and deterministic CLI-banner alignment changes on top of that working parser.

## Download tracking

v0.0.7 maintains persistent state under:

```text
runtime\state\downloads.db
```

Each successful download records the Fortinet document URL, resolved PDF URL, local filename, and remote ETag when available. Future inventory/download runs classify each PDF as:

- `NEW` - no previous tracked download.
- `UNCHANGED` - same document/PDF identity and the local file is present.
- `CHANGED` - the resolved PDF URL, filename, or ETag changed.
- `MISSING_LOCAL` - the PDF was tracked previously but the local file is gone.

Download mode automatically skips `UNCHANGED` files and retrieves only new, changed, or missing PDFs. Tracking state lives under `runtime/`, so normal ZIP-overlay upgrades preserve it.

## Version-aware catalogue

v0.0.8 adds a historical documentation catalogue:

```text
runtime\state\catalogue.db
```

The catalogue records the Fortinet document URL, product, document family, source-path version, inferred document version, PDF URL, remote filename, ETag, Content-Length, SHA-256, first seen, last seen, local filename, lifecycle status, and the product catalogue URL that exposed it.

The new command:

```bat
run.bat check https://docs.fortinet.com/product/<product>
```

checks the live product page without downloading and reports newly observed documents/versions, in-place updates, known versions, duplicate content, and locally missing PDFs.

SHA-256 is the authoritative local content identity. If the same bytes are exposed through another document URL or filename, the downloader reuses the existing local PDF rather than storing another copy. If a nominally identical version is republished with different bytes, the old file is retained and the replacement receives a short SHA-256 suffix so history is not overwritten.

## Current limitations

PDF download commands process one Fortinet product/version page at a time. The all-product inventory visits the entire live product list.

Not yet implemented:

- all-version traversal beyond what a product root already exposes
- document-type filtering
- removed-from-catalogue reporting
- richer human-readable corpus manifests

See `docs/ARCHITECTURE.md` and `docs/VALIDATION.md` for implementation and validation details.


## FortiWeb note

FortiWeb product pages use document anchors where attributes such as `class` can appear before `href`. v0.0.6 discovers relative `/document/...` targets regardless of that attribute ordering and de-duplicates repeated links.

Use the product root:

```bat
run.bat inventory https://docs.fortinet.com/product/fortiweb/
```

The Windows CI suite includes this FortiWeb root inventory as a regression test.


## FortiCamera note

FortiCamera uses the same class-before-href anchor pattern as FortiWeb and publishes document paths under `/document/forticamera/latest/...`. v0.0.6 supports this structure directly.

Use:

```bat
run.bat inventory https://docs.fortinet.com/product/forticamera
```

The Windows CI suite includes FortiCamera root inventory as a permanent regression test.

## Documents without PDFs

Some Fortinet product pages contain documentation entries that do not expose a `reader-pdf` target. v0.0.6 reports these as `No PDF available` and skips them without treating them as parser/download failures. Network errors, broken document pages, failed downloads, and zero-byte PDFs remain failures.


See `docs/TRACKING.md` for the tracking-state format and change-detection rules.


See `docs/CATALOGUE.md` for the version/history schema and de-duplication rules.


## v0.0.9 multi-source acquisition

The downloader now supports three Fortinet source families while preserving a shared local corpus.

### Product documentation

Existing product URLs continue to work unchanged:

```bat
run.bat inventory https://docs.fortinet.com/product/fortipam/7.0
run.bat check https://docs.fortinet.com/product/fortipam/7.0
run.bat download https://docs.fortinet.com/product/fortipam/7.0
```

### Specialist Solution Hubs

List the current Solution Hub entries:

```bat
run.bat hubs
```

Use a solution page with the normal inventory/check/download commands:

```bat
run.bat inventory https://docs.fortinet.com/sdwan/8.0
run.bat check https://docs.fortinet.com/sdwan/8.0
run.bat download https://docs.fortinet.com/sdwan/8.0
```

Solution pages can curate deep links into existing product guides and direct Fortinet-hosted PDF resources. They use the same `catalogue.db` and SHA-256 content identity as product downloads, so a guide already present through a product page is reused rather than downloaded again.

Solution-to-resource provenance is retained in:

```text
runtime\state\sources.db
```

### Fortinet Community Knowledge Base

List discoverable KB product/use-case categories:

```bat
run.bat kb categories
```

Inventory or check a category without fetching article bodies:

```bat
run.bat kb inventory https://community.fortinet.com/fortigate-3
run.bat kb check https://community.fortinet.com/fortigate-3
```

Synchronize the category's article corpus:

```bat
run.bat kb sync https://community.fortinet.com/fortigate-3
```

An optional final numeric argument limits processing, which is useful for testing:

```bat
run.bat kb sync https://community.fortinet.com/fortigate-3 10
```

Article discovery uses Fortinet Community's topic sitemaps rather than the category page's featured-content stream. Raw article HTML is retained losslessly under:

```text
runtime\kb\articles\<category>\
```

Current state and prior changed revisions are tracked in:

```text
runtime\state\kb.db
runtime\state\kb-history.db
```

### Native self-update

Update the application from the current `main` branch:

```bat
run.bat update
```

The updater uses Windows-native `curl.exe`, `tar.exe`, `robocopy.exe`, and `cscript.exe`. It stages itself under `runtime\temp`, downloads/extracts the GitHub ZIP, overlays application files, verifies the new version, and runs the updated installer. The entire `runtime\` tree is excluded from the overlay so PDFs, KB articles, and state databases survive upgrades.

Starting with v0.0.15, the updater then runs a transactional corpus-layout migration. Existing flat PDFs are retained and moved into deterministic product/version, Solution Hub, or Ordering Guides folders, and `downloads.db`, `catalogue.db`, and `sources.db` are rewritten to the new relative paths. If the migration cannot complete safely, it rolls back the file moves/database rewrites and the update fails closed.

## Metadata-only documentation indexing (v0.0.17)

`run.bat docs products` discovers products from the Fortinet documentation catalogue. `run.bat docs index [product]` visits HTML document pages, reads `reader-pdf` links, and records metadata into `runtime\state\docs-index.db` without downloading PDF bodies. `run.bat docs check [product]` performs read-only comparison, `run.bat docs status` reports index size, and `run.bat docs reconcile --preview` lists unique filename-based candidate matches for already downloaded `runtime\downloads\unclassified` PDFs without moving them. Remote filename matches are **not** verified SHA-256 matches and are never applied automatically.

The indexer requires HTTPS connectivity for discovery only; the existing offline install/doctor remain offline-compatible. Product discovery reflects URLs exposed by the website and may not be exhaustive. Indexing may take time; run scoped product indexing for targeted scans.

## Windows SSL-inspection / Schannel revocation availability (v0.0.18)

All application `curl.exe` requests use `--ssl-revoke-best-effort`. On Windows Schannel, this permits TLS connections if the revocation distribution point is unavailable (for example, behind enterprise SSL inspection) without turning off certificate trust-chain and hostname validation. Known revoked certificates and other TLS validation failures are still rejected. This is **not** `-k`/`--insecure`; administrators must provision a trusted enterprise root for intercepted HTTPS certificates.

If an existing v0.0.17 updater cannot retrieve GitHub due to the same Schannel problem, retrieve the `main.zip` archive using an approved browser, extract it separately, and follow the documented safe ZIP overlay process while preserving `runtime`; avoid deleting or overwriting local state. The updated updater itself supports Schannel revocation best-effort once installed.
