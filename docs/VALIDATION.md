# Validation

## macOS

Run these commands from the repository root on macOS using the system Bash. The fixture tests use temporary directories and exercise real local parsers and file operations.

```bash
./install.sh
./run.sh selftest
/bin/bash tests/macos-sources.sh
/bin/bash tests/macos-migration.sh
/bin/bash tests/macos-update.sh
```

Expect a pass message from each command. The tests cover PDF discovery and deduplication, KB change tracking, Windows-format state, ZIP repair, and rollback. The macOS CI workflow also inventories FortiPAM 7.0 and builds its metadata index from live HTML. Counts depend on the current catalogue.

## Catalogue-wide inventory

Run the offline catalogue fixture on Windows with `cscript //nologo tests\inventory-all.wsf`. On macOS, run `cat scripts/docs-index.js tests/inventory-all.js | /usr/bin/osascript -l JavaScript -`. Both exercise the shared indexer against a changing catalogue, including duplicate links, documents without PDFs, and failures followed by successful products. The fixture rejects unexpected network requests.

To verify a live run, use `run.bat inventory all` or `./run.sh inventory all` and inspect `runtime/state/product-inventory.tsv`. Every discovered product should have a final status. PDF addresses and unresolved reader URLs appear in `product-documents.tsv`.

## Current validated baseline

The working parser baseline was established in v0.0.4 and retained in v0.0.5.

### Windows CI

GitHub Actions run `37592012850` executed the real Batch application on Windows Server 2025 and passed:

- `install.bat`
- `run.bat doctor`
- `run.bat selftest`
- live FortiPAM 7.0 inventory
- live FortiPAM 7.0 download
- non-empty PDF checks

Live result:

```text
Documents discovered : 6
PDF targets resolved  : 6
Warnings/failures     : 0
```

### Restricted workstation

The same v0.0.4 workflow was subsequently confirmed on the restricted Windows workstation. FortiPAM 7.0 PDF downloads completed successfully.

## FortiPAM 7.0 corpus

The validated product page resolves:

- Getting Started
- Administration Guide
- Release Notes
- FortiPAM Ports
- Examples
- Best Practices

## Release discipline

Parser changes must continue to pass the Windows validation workflow before merge. Static review alone is not sufficient for CMD parsing changes.


## v0.0.6 multi-product regression coverage

Windows CI now validates:
- FortiPAM 7.0 inventory and full PDF download
- FortiWeb root inventory using class-before-href document anchors
- FortiCamera root inventory using `/document/forticamera/latest/...` paths

A document page with no `reader-pdf` target is treated as a non-fatal skip and is counted separately from warnings/failures.


## v0.0.7 tracking regression

Windows validation now performs two consecutive live FortiPAM 7.0 downloads in the same workspace.

The first run must:
- create `runtime\state\downloads.db`;
- download non-empty PDFs;
- write FortiPAM document records into the tracking database.

The second run must:
- return success;
- report `Downloaded/updated : 0`;
- report `Unchanged/skipped : 6`;
- report `Unchanged PDFs : 6`.

The cmd.exe self-test also validates the four tracking classifications: `NEW`, `UNCHANGED`, `CHANGED`, and `MISSING_LOCAL`.


## v0.0.8 version-catalogue regression

The Windows self-test now also validates:

- FortiCamera `latest` path plus concrete version inference from a PDF filename;
- catalogue writes and family/version lookup;
- SHA-256 duplicate lookup;
- historical revision retention when the same document URL receives different content.

The live FortiPAM workflow additionally validates:

1. first versioned download creates both `downloads.db` and `catalogue.db`;
2. catalogue contains FortiPAM `CURRENT` rows;
3. `run.bat check` reports zero new versions, zero in-place updates, and six unchanged PDFs after the first download;
4. a second download still retrieves zero files and skips all six unchanged PDFs.

FortiCamera and FortiWeb live inventory regressions remain mandatory.


## v0.0.9 multi-source regression

The release gate extends the existing product-document tests with:

- live `https://docs.fortinet.com/sdwan/8.0` Solution Hub resource discovery;
- creation/readback of `runtime\state\sources.db`;
- live Fortinet Community KB category discovery including FortiGate;
- bounded synchronization of two FortiGate KB articles from the Community topic sitemaps;
- repeat KB check proving both synchronized articles classify unchanged;
- synthetic `run.bat update` using a locally generated ZIP, proving application version replacement and preservation of a marker under `runtime\`.

The full KB corpus is not downloaded in CI; the production command has no limit by default, while CI uses the optional numeric limit.
