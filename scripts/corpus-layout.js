// Fortinet Docs Downloader corpus layout migration.
// Shared migration rules for Windows Script Host and macOS JXA.
// Usage: cscript //nologo scripts\corpus-layout.js migrate <runtime-dir>

function runTool(args, host) {
  function echo(text) { if (host) host.echo(text); else WScript.Echo(text); }
  if (args.length < 2 || String(args[0]).toLowerCase() !== "migrate") {
    echo("Usage: corpus-layout.js migrate <runtime-dir>");
    return 2;
  }

  var fso = host ? host.fs : new ActiveXObject("Scripting.FileSystemObject");
  var runtime = fso.GetAbsolutePathName(args[1]);
  var downloads = fso.BuildPath(runtime, "downloads");
  var state = fso.BuildPath(runtime, "state");
  var catalogue = fso.BuildPath(state, "catalogue.db");
  var manifest = fso.BuildPath(state, "downloads.db");
  var sources = fso.BuildPath(state, "sources.db");
  var work = fso.BuildPath(runtime, "temp");
  var txn = fso.BuildPath(work, "layout-v2-migration");

  function ensureDir(path) {
    if (fso.FolderExists(path)) return;
    var parent = fso.GetParentFolderName(path);
    if (parent && !fso.FolderExists(parent)) ensureDir(parent);
    fso.CreateFolder(path);
  }

  function readLines(path) {
    var out = [];
    if (!fso.FileExists(path)) return out;
    if (host) return host.readLines(path);
    var h = fso.OpenTextFile(path, 1, false, -2);
    while (!h.AtEndOfStream) out.push(h.ReadLine());
    h.Close();
    return out;
  }

  function writeLines(path, lines) {
    if (host) return host.write(path, lines.length ? lines.join("\r\n") + "\r\n" : "");
    var h = fso.CreateTextFile(path, true, false);
    for (var i = 0; i < lines.length; i++) h.WriteLine(lines[i]);
    h.Close();
  }

  function safePart(value, fallback) {
    var s = String(value || "");
    if (!s || s === "-" || s.toLowerCase() === "unknown") s = fallback;
    s = s.replace(/[<>:"\/\\|?*]/g, "_").replace(/[. ]+$/g, "");
    return s || fallback;
  }

  function normRel(value) {
    return String(value || "").replace(/\//g, "\\");
  }

  function isNested(value) {
    value = normRel(value);
    return value.indexOf("\\") >= 0;
  }

  function destinationFor(row, filename) {
    var product = String(row[1] || "unknown");
    var sourceVersion = String(row[3] || "unknown");
    var documentVersion = String(row[4] || "unknown");
    var catalogueUrl = String(row[14] || "");
    var name = safePart(filename, "document.pdf");

    if (catalogueUrl.toLowerCase().indexOf("https://docs.fortinet.com/ordering-guides") === 0 ||
        product.toLowerCase() === "solution-ordering-guides") {
      return "ordering-guides\\" + name;
    }

    if (product.toLowerCase().indexOf("solution-") === 0) {
      var solution = safePart(product.substring(9), "unknown");
      var sv = safePart(sourceVersion, "latest");
      return "solution-hubs\\" + solution + "\\" + sv + "\\" + name;
    }

    var prod = safePart(product, "unknown");
    var ver = documentVersion;
    if (!ver || ver === "-" || ver.toLowerCase() === "unknown") ver = sourceVersion;
    ver = safePart(ver, "unknown");
    return "products\\" + prod + "\\" + ver + "\\" + name;
  }

  function priority(row) {
    var product = String(row[1] || "").toLowerCase();
    var catalogueUrl = String(row[14] || "").toLowerCase();
    if (product.indexOf("solution-") !== 0) return 30;
    if (catalogueUrl.indexOf("https://docs.fortinet.com/ordering-guides") === 0 ||
        product === "solution-ordering-guides") return 20;
    return 10;
  }

  ensureDir(downloads);
  ensureDir(state);
  ensureDir(work);
  if (fso.FolderExists(txn)) {
    echo("[FAIL] Prior transaction directory remains; manual recovery required: " + txn);
    return 7;
  }

  var rows = readLines(catalogue);
  var choices = {};
  for (var i = 0; i < rows.length; i++) {
    if (!rows[i]) continue;
    var fields = rows[i].split("|");
    if (fields.length < 15) continue;
    var local = normRel(fields[12]);
    if (!local || local === "-" || isNested(local)) continue;
    var key = local.toLowerCase();
    var candidate = { row: fields, score: priority(fields), dest: destinationFor(fields, local) };
    if (!choices[key] || candidate.score > choices[key].score) choices[key] = candidate;
  }


  // Recover filename hints from historical acquisition rows.
  var hints = {};
  function hint(name, url) {
    if (!name || isNested(name) || name === "-") return;
    var match = String(url).match(/^https:\/\/docs\.fortinet\.com\/document\/([^\/]+)\/([^\/]+)\//i);
    if (!match) return;
    var key = name.toLowerCase();
    var dst = "products\\" + safePart(match[1], "unknown") + "\\" + safePart(match[2], "unknown") + "\\" + name;
    if (Object.prototype.hasOwnProperty.call(hints, key) && hints[key] !== dst) hints[key] = null;
    else if (!Object.prototype.hasOwnProperty.call(hints, key)) hints[key] = dst;
  }
  var legacyManifest = readLines(manifest);
  for (var k = 0; k < legacyManifest.length; k++) {
    var mr = legacyManifest[k].split("|");
    if (mr.length >= 5) hint(mr[4], mr[0]);
  }
  var legacySources = readLines(sources);
  for (var s = 0; s < legacySources.length; s++) {
    var sr = legacySources[s].split("|");
    if (sr.length >= 7) hint(sr[6], sr[1]);
  }

  var mapping = {};
  var mappingCount = 0;
  var planned = [];
  for (var key in choices) {
    if (!choices.hasOwnProperty(key)) continue;
    var oldRel = normRel(choices[key].row[12]);
    var newRel = normRel(choices[key].dest);
    var src = fso.BuildPath(downloads, oldRel);
    var dst = fso.BuildPath(downloads, newRel);

    if (!fso.FileExists(src)) {
      if (fso.FileExists(dst)) {
        mapping[key] = newRel;
        mappingCount++;
        continue;
      }
      echo("[WARN] Catalogue file is not present locally; leaving reference unchanged: " + oldRel);
      continue;
    }

    if ((fso.FileExists(dst) || fso.FolderExists(dst)) && src.toLowerCase() !== dst.toLowerCase()) {
      echo("[FAIL] Migration destination already exists: " + newRel);
      return 5;
    }

    mapping[key] = newRel;
    mappingCount++;
    if (src.toLowerCase() !== dst.toLowerCase()) planned.push({ oldRel: oldRel, newRel: newRel, src: src, dst: dst });
  }


  // Migrate every remaining root PDF even when it has no eligible catalogue row.
  var names = [];
  if (host) {
    names = host.files(downloads);
  } else {
    var rootFiles = new Enumerator(fso.GetFolder(downloads).Files);
    for (; !rootFiles.atEnd(); rootFiles.moveNext()) names.push(rootFiles.item().Name);
  }
  var unclassified = 0;
  var rootNames = {};
  for (var fi = 0; fi < names.length; fi++) {
    var name = names[fi];
    if (!/\.pdf$/i.test(name)) continue;
    var rootKey = name.toLowerCase();
    // Windows tracking keys are case-insensitive, even on a case-sensitive Mac volume.
    if (Object.prototype.hasOwnProperty.call(rootNames, rootKey)) {
      echo("[FAIL] Case-insensitive filename collision: " + rootNames[rootKey] + " and " + name);
      return 5;
    }
    rootNames[rootKey] = name;
    if (mapping[rootKey]) continue;
    var dstRel = hints[rootKey] || ("unclassified\\" + name);
    var dstPath = fso.BuildPath(downloads, dstRel);
    if (fso.FileExists(dstPath) || fso.FolderExists(dstPath)) {
      echo("[FAIL] Existing destination collision: " + dstRel);
      return 5;
    }
    if (!hints[rootKey]) unclassified++;
    mapping[rootKey] = dstRel;
    mappingCount++;
    planned.push({ oldRel: name, newRel: dstRel, src: fso.BuildPath(downloads, name), dst: dstPath });
  }

  // Acquire the transaction directory only after planning succeeds. CreateFolder
  // fails if another process claimed it while we were inspecting the corpus.
  fso.CreateFolder(txn);
  var replacements = [];
  var moved = [];

  function replacement(path, name) {
    var file = { live: path, fresh: fso.BuildPath(txn, name + ".new"),
      backup: fso.BuildPath(txn, name + ".bak"), saved: false, installed: false };
    replacements.push(file);
    return file;
  }

  function rewrite(path, fieldIndex, name) {
    var input = readLines(path);
    var changed = !fso.FileExists(path);
    for (var n = 0; n < input.length; n++) {
      var fields = input[n].split("|");
      if (fields.length <= fieldIndex) continue;
      var key = normRel(fields[fieldIndex]).toLowerCase();
      if (!Object.prototype.hasOwnProperty.call(mapping, key)) continue;
      fields[fieldIndex] = mapping[key];
      input[n] = fields.join("|");
      changed = true;
    }
    // An already migrated database keeps its original bytes and line endings.
    if (changed) writeLines(replacement(path, name).fresh, input);
  }

  try {
    rewrite(catalogue, 12, "catalogue.db");
    rewrite(manifest, 4, "downloads.db");
    rewrite(sources, 6, "sources.db");
    var marker = replacement(fso.BuildPath(state, "corpus-layout-v2.ok"), "corpus-layout-v2.ok");
    writeLines(marker.fresh, ["layout=2", "moved=" + planned.length, "updated_references=" + mappingCount]);

    for (var p = 0; p < planned.length; p++) {
      ensureDir(fso.GetParentFolderName(planned[p].dst));
      fso.MoveFile(planned[p].src, planned[p].dst);
      moved.push(planned[p]);
    }

    for (var d = 0; d < replacements.length; d++) {
      var file = replacements[d];
      if (fso.FolderExists(file.live)) throw Error("Expected a state file: " + file.live);
      if (fso.FileExists(file.live)) {
        fso.MoveFile(file.live, file.backup);
        file.saved = true;
      }
      fso.MoveFile(file.fresh, file.live);
      file.installed = true;
    }
  } catch (e) {
    echo("[FAIL] Corpus layout migration failed: " + e.message);
    var restored = true;
    for (var q = replacements.length - 1; q >= 0; q--) {
      var original = replacements[q];
      try {
        if (original.installed) fso.MoveFile(original.live, original.fresh);
        if (original.saved) fso.MoveFile(original.backup, original.live);
      } catch (dbError) {
        echo("[FAIL] Could not restore " + original.live + ": " + dbError.message);
        restored = false;
      }
    }
    for (var r = moved.length - 1; r >= 0; r--) {
      try {
        fso.MoveFile(moved[r].dst, moved[r].src);
      } catch (moveError) {
        echo("[FAIL] Could not restore " + moved[r].src + ": " + moveError.message);
        restored = false;
      }
    }
    if (restored) fso.DeleteFolder(txn, true);
    else echo("[FAIL] Recovery files are in " + txn);
    return 6;
  }

  // A cleanup error after commit must never trigger a rollback from partially
  // removed backups. Leave the transaction guard in place for inspection.
  try {
    fso.DeleteFolder(txn, true);
  } catch (cleanupError) {
    echo("[WARN] Migration committed. Check the transaction directory: " + txn);
  }
  echo("[PASS] Corpus layout migration complete.");
  echo("       Files moved          : " + moved.length);
  echo("       References updated   : " + mappingCount);
  echo("       Unclassified PDFs    : " + unclassified);
  echo("       Download root        : " + downloads);
  return 0;
}

if (typeof WScript !== "undefined") {
  var args = [];
  for (var i = 0; i < WScript.Arguments.length; i++) args.push(WScript.Arguments.Item(i));
  WScript.Quit(runTool(args, null));
}
