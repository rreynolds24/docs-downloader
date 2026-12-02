// Shared documentation metadata index (Windows Script Host and macOS JXA).
// Reads official HTTPS catalogue and reader HTML. PDF URLs are recorded as metadata.
// Usage: cscript //nologo scripts\docs-index.js <products|index|check|status|reconcile|inventory-all> <runtime> [product|--preview]
// The native Windows text stream handles UTF-8 HTML and portable state. Older
// installations may contain state in the workstation's legacy code page.
function readWindowsText(fso, path) {
  var stream = new ActiveXObject("ADODB.Stream");
  stream.Type = 2;
  stream.Charset = "utf-8";
  stream.Open();
  try {
    stream.LoadFromFile(path);
    var text;
    try { text = stream.ReadText(-1); }
    catch (encodingError) { text = null; }
    if (text !== null && text.indexOf("\uFFFD") < 0) return text.replace(/^\uFEFF/, "");
  } finally { stream.Close(); }
  var file = fso.OpenTextFile(path, 1, false, -2);
  try { return file.AtEndOfStream ? "" : file.ReadAll(); }
  finally { file.Close(); }
}

function writeWindowsText(path, text) {
  var stream = new ActiveXObject("ADODB.Stream");
  stream.Type = 2;
  stream.Charset = "utf-8";
  stream.Open();
  try {
    stream.WriteText(text);
    // Strip the UTF-8 BOM so TSV headers and indexes match macOS byte for byte.
    stream.Position = 0;
    stream.Type = 1;
    stream.Position = 3;
    var bytes = new ActiveXObject("ADODB.Stream");
    bytes.Type = 1;
    bytes.Open();
    try {
      stream.CopyTo(bytes);
      bytes.SaveToFile(path, 2);
    } finally { bytes.Close(); }
  } finally { stream.Close(); }
}

function runTool(args, host) {
  var mode = String(args[0] || "").toLowerCase();
  var fso = host ? host.fs : new ActiveXObject("Scripting.FileSystemObject");
  function echo(text) {
    if (host) host.echo(text);
    else WScript.Echo(text);
  }
  if (args.length < 2 || !/^(products|index|check|status|reconcile|inventory-all)$/.test(mode)) {
    echo("Usage: docs-index.js <products|index|check|status|reconcile|inventory-all> <runtime> [product|--preview]");
    return 2;
  }
  var runtime = fso.GetAbsolutePathName(String(args[1]));
  var scope = String(args[2] || "");
  if (mode === "inventory-all" && scope) {
    echo("Usage: inventory all");
    return 2;
  }
  var origin = "https://docs.fortinet.com";
  var state = fso.BuildPath(runtime, "state");
  var db = fso.BuildPath(state, "docs-index.db");
  var report = fso.BuildPath(state, "product-inventory.tsv");
  var documents = fso.BuildPath(state, "product-documents.tsv");
  var temp = fso.BuildPath(runtime, "temp");
  var work = (host && host.work) || fso.BuildPath(temp, "docs-index-work");

  function mkdir(path) {
    if (fso.FolderExists(path)) return;
    var parent = fso.GetParentFolderName(path);
    if (parent && !fso.FolderExists(parent)) mkdir(parent);
    fso.CreateFolder(path);
  }
  function read(path) {
    if (!fso.FileExists(path)) return "";
    if (host) return host.read(path);
    return readWindowsText(fso, path);
  }
  function clean(s){return String(s||"").replace(/[\r\n\t|]/g," ").replace(/^\s+|\s+$/g,"");}
  function uniq(values) {
    var seen = {}, out = [];
    for (var i = 0; i < values.length; i++) {
      var key = "$" + values[i].toLowerCase();
      if (!seen[key]) { seen[key] = true; out.push(values[i]); }
    }
    return out;
  }
  function matchLinks(html, path) {
    var found = [], anchors = /<a\b[^>]*>/ig, tag;
    while ((tag = anchors.exec(html)) !== null) {
      var href = /\shref\s*=\s*["']([^"']+)["']/i.exec(tag[0]);
      if (!href) continue;
      var url = href[1].split(/[?#]/)[0].replace(/&amp;/gi, "&");
      if (url.indexOf(path) === 0) url = origin + url;
      if (url.indexOf(origin + path) === 0) found.push(url);
    }
    return uniq(found);
  }
  function pdfLinks(html, downloadView) {
    var links = [], anchors = /<a\b[^>]*>/ig, tag;
    while ((tag = anchors.exec(html)) !== null) {
      var reader = /\sid\s*=\s*["']reader-pdf["']/i.test(tag[0]);
      var attachment = downloadView && /\sclass\s*=\s*["'](?:[^"']*\s)?download-row__name(?:\s[^"']*)?["']/i.test(tag[0]);
      if (!reader && !attachment) continue;
      var href = /\shref\s*=\s*["'](https:\/\/[^"']+)["']/i.exec(tag[0]);
      if (!href) continue;
      var url = href[1].replace(/&amp;/gi, "&");
      if (reader || (/^https:\/\/(?:(?:www\.)?fortinet\.com|docs\.fortinet\.com|fortinetweb\.s3\.amazonaws\.com)\//i.test(url) &&
          /\.pdf(?:[?#]|$)/i.test(url))) links.push(url);
    }
    return uniq(links);
  }
  function isMetadataPage(url) {
    if (url.substring(0, origin.length + 1).toLowerCase() !== origin + "/" || /[\s\x00-\x1f\x7f"<>\\|]/.test(url)) return false;
    var path = url.substring(origin.length).split(/[?#]/)[0];
    // Version identifiers can contain dots. Reader slugs and chapter IDs are
    // path components, not file attachments.
    return /^\/products\/?$/.test(path) ||
      /^\/product\/[\w-]+(?:\/(?:[\w-]+|\d+(?:\.\d[\w-]*)+(?:\.[a-z])?))?\/?$/.test(path) ||
      /^\/document\/[\w-]+\/[\w-]+(?:\.\d[\w-]*)*(?:\.[a-z])?\/(?:[\w-]+\/)*[\w-]+(?:\.html?)?\/?$/i.test(path);
  }
  function redirectTarget(from, location) {
    if (!location || /[\s\x00-\x1f\x7f"<>\\|]/.test(location)) throw Error("Invalid redirect from " + from);
    location = location.split("#")[0];
    if (/^[a-z][a-z0-9+.-]*:/i.test(location)) return location;
    if (location.indexOf("//") === 0) return "https:" + location;
    var base = from.split(/[?#]/)[0];
    if (!location) return base;
    if (location.charAt(0) === "?") return base + location;
    var path = location.charAt(0) === "/" ? location : base.substring(origin.length).replace(/[^/]*$/, "") + location;
    var query = path.indexOf("?"), parts = (query < 0 ? path : path.substring(0, query)).split("/"), result = [];
    for (var i = 1; i < parts.length; i++) {
      if (parts[i] === "..") result.pop();
      else if (parts[i] !== ".") result.push(parts[i]);
    }
    return origin + "/" + result.join("/") + (query < 0 ? "" : path.substring(query));
  }
  function startRequest(url, output) {
    if (!isMetadataPage(url)) throw Error("Unapproved documentation URL: " + url);
    if (host) {
      if (host.startFetch) return host.startFetch(url, output);
      host.fetch(url, output);
      return function () {};
    }
    // Launch curl directly; the caller validates each redirect before another GET.
    var command = 'curl.exe --disable --ssl-revoke-best-effort --globoff --fail --silent --show-error ' +
      '--connect-timeout 15 --max-time 60 --proto "=https" --dump-header "' + output + '.headers" ' +
      '--output "' + output + '" -- "' + url + '"';
    var child = new ActiveXObject("WScript.Shell").Exec(command);
    return function () {
      while (child.Status === 0) WScript.Sleep(50);
      if (child.ExitCode !== 0) throw Error("HTTPS request failed (" + child.ExitCode + "): " + url);
    };
  }
  function startFetch(url, output) {
    var finish = startRequest(url, output);
    return function () {
      for (var hops = 0; ; hops++) {
        finish();
        // Ignore intermediary response headers (e.g. a proxy CONNECT).
        var raw = read(output + ".headers");
        if (!raw) return ""; // Offline transports can supply HTML directly.
        var blocks = raw.replace(/\r/g, "").split(/\n(?=HTTP\/)/i), headers = blocks[blocks.length - 1];
        var status = /^HTTP\/[\d.]+\s+(\d{3})\b/i.exec(headers);
        if (!status) throw Error("Missing HTTP response status for " + url);
        if (/^2/.test(status[1])) {
          var type = /^content-type:[ \t]*([^;\s]+)/im.exec(headers);
          if (type && !/^(text\/html|application\/xhtml\+xml)$/i.test(type[1])) throw Error("Expected HTML at " + url);
          return "";
        }
        var next = /^location:[ \t]*([^\n]+)$/im.exec(headers);
        if (!/^(301|302|303|307|308)$/.test(status[1]) || !next || hops >= 8) throw Error("Invalid or excessive redirects at " + url);
        url = redirectTarget(url, next[1].replace(/[ \t]+$/, ""));
        if (/^https:\/\/(?:docs\.fortinet\.com|(?:www\.)?fortinet\.com|fortinetweb\.s3\.amazonaws\.com)\/[^?#]*\.pdf(?:\?[^#]*)?$/i.test(url))
          return url;
        finish = startRequest(url, output);
      }
    };
  }
  function fetchPage(url) {
    var out = fso.BuildPath(work, "page.html");
    if (startFetch(url, out)()) throw Error("Expected an HTML catalogue page at " + url);
    return read(out);
  }
  function title(html){var m=html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);return clean(m?m[1].replace(/<[^>]*>/g,""):"");}
  function load() {
    var path = db;
    if (!host && !fso.FileExists(db) && fso.FileExists(db + ".previous")) path = db + ".previous";
    var map = {}, lines = read(path).split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
      if (!lines[i] || lines[i].charAt(0) === "#") continue;
      var row = lines[i].split("\t");
      if (row.length >= 7) map[row[0]] = row;
    }
    return map;
  }
  function writeState(path, text) {
    mkdir(state);
    if (host) { host.write(path, text); return; }
    var pending = path + ".new", previous = path + ".previous";
    // Recover either side of an interrupted Windows file replacement.
    if (fso.FileExists(previous)) {
      if (fso.FileExists(path)) fso.DeleteFile(previous, true);
      else fso.MoveFile(previous, path);
    }
    writeWindowsText(pending, text);
    if (fso.FileExists(path)) fso.MoveFile(path, previous);
    try { fso.MoveFile(pending, path); }
    catch (e) {
      if (fso.FileExists(previous)) fso.MoveFile(previous, path);
      throw e;
    }
    if (fso.FileExists(previous)) fso.DeleteFile(previous, true);
  }
  function save(map) {
    var keys = [], lines = ["#docs-index-v1\turl\tproduct\tversion\ttitle\tpdf_url\tpdf_filename\tlast_seen"];
    for (var key in map) if (map.hasOwnProperty(key)) keys.push(key);
    keys.sort();
    for (var i = 0; i < keys.length; i++) lines.push(map[keys[i]].join("\t"));
    writeState(db, lines.join("\r\n") + "\r\n");
  }
  function documentRecord(url, html, redirectedPdf) {
    var identity = /^https:\/\/docs\.fortinet\.com\/document\/([^/]+)\/([^/]+)\/.+/i.exec(url);
    if (!identity) throw Error("Unrecognized document URL: " + url);
    var downloadView = /\sclass\s*=\s*["'](?:[^"']*\s)?download-view(?:\s[^"']*)?["']/i.test(html);
    var pdfs = redirectedPdf ? [redirectedPdf] : pdfLinks(html, downloadView);
    var reader = /\sclass\s*=\s*["'](?:[^"']*\s)?(?:reader|reader__page)(?:\s[^"']*)?["']/i.test(html);
    if (!pdfs.length && !downloadView && !reader) throw Error("Missing Fortinet document or attachment page");
    var pdf = pdfs[0] || "";
    var name = pdf ? pdf.split(/[?#]/)[0].split("/").pop() : "";
    try { name = decodeURIComponent(name); } catch (ignore) {} // Keep names containing a literal %.
    return {pdfs: pdfs, metadata: [url, clean(identity[1]), clean(identity[2]), title(html) || clean(name),
      clean(pdf), clean(name), new Date().toUTCString()]};
  }
  function products() {
    var page = fetchPage(origin + "/products"), slugs = [];
    if (!/\sclass\s*=\s*["'](?:[^"']*\s)?products-index(?:\s[^"']*)?["']/i.test(page) &&
        !/<title[^>]*>\s*All Products\s*\|\s*Fortinet Document Library\s*<\/title>/i.test(page))
      throw Error("Missing Fortinet product directory markers.");
    var links = matchLinks(page, "/product/");
    for (var i = 0; i < links.length; i++) {
      var slug = links[i].substring((origin + "/product/").length).split("/")[0];
      if (/^[a-z0-9][a-z0-9_-]*$/i.test(slug)) slugs.push(slug.toLowerCase());
    }
    slugs = uniq(slugs);
    if (!slugs.length) throw Error("No product links found in the Fortinet catalogue.");
    return slugs;
  }
  function resultCount(map){var n=0;for(var k in map)if(map.hasOwnProperty(k))n++;return n;}
  if(mode==="status"){var existing=load();echo("Indexed documents : "+resultCount(existing));echo("Index file        : "+db);return 0;}
  if(mode==="reconcile"){if(scope && scope!=="--preview"){echo("[FAIL] Only --preview is supported; no local PDF moves are permitted.");return 2;}
    var idx=load(),byName={},amb={},root=fso.BuildPath(fso.BuildPath(runtime,"downloads"),"unclassified"),hits=0,unmatched=0;
    for(var key in idx)if(idx.hasOwnProperty(key)){var row=idx[key],fn=row[5].toLowerCase();if(!fn)continue;if(byName[fn]&&byName[fn]!==row[0])amb[fn]=true;else byName[fn]=row[0];}
    function candidate(name) {
      if (!/\.pdf$/i.test(name)) return;
      var fn = name.toLowerCase();
      if (byName[fn] && !amb[fn]) {
        hits++; echo("CANDIDATE\t" + name + "\t" + byName[fn]);
      } else {
        unmatched++; echo((amb[fn] ? "AMBIGUOUS" : "UNRESOLVED") + "\t" + name);
      }
    }
    if (fso.FolderExists(root)) {
      if (host) {
        var names = host.files(root);
        for (var fi = 0; fi < names.length; fi++) candidate(names[fi]);
      } else {
        var en = new Enumerator(fso.GetFolder(root).Files);
        for (; !en.atEnd(); en.moveNext()) candidate(en.item().Name);
      }
    }
    echo("Unique filename candidates: "+hits+"; unresolved/ambiguous: "+unmatched+". No files moved.");return 0;
  }
  function writeReport(rows) {
    var lines = ["product\tproduct_url\tstatus\tdocument_links\tdocuments_indexed\tpdf_links\tfailures"];
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      lines.push([r.slug, r.url, r.status, r.links, r.indexed, r.pdfs, r.failed].join("\t"));
    }
    writeState(report, lines.join("\r\n") + "\r\n");
  }

  function scan(slugs) {
    var bulk = mode === "inventory-all", map = load(), observed = {}, rows = [];
    var added = 0, updated = 0, visited = 0, failures = 0, complete = 0, empty = 0;
    var detail = ["product\tdocument_url\ttitle\tpdf_url\tstatus"];
    for (var i = 0; i < slugs.length; i++)
      rows.push({slug: slugs[i], url: origin + "/product/" + slugs[i], status: "PENDING",
        links: 0, indexed: 0, pdfs: 0, failed: 0});
    if (bulk) {
      echo("Products discovered: " + rows.length);
      writeState(documents, detail[0] + "\r\n");
      writeReport(rows);
    }

    function failed(row, message) { row.failed++; failures++; echo("[WARN] " + clean(String(message))); }
    function recordSuccess(row, record) {
      row.indexed++;
      row.pdfs += record.pdfs.length;
      if (!bulk) return;
      var pdfs = record.pdfs.length ? record.pdfs : [""];
      for (var i = 0; i < pdfs.length; i++)
        detail.push([row.slug, record.metadata[0], record.metadata[3], clean(pdfs[i]), "INDEXED"].join("\t"));
    }
    function recordFailure(row, url, error) {
      failed(row, url + " " + error.message);
      if (bulk) detail.push([row.slug, clean(url), "", "", "UNRESOLVED"].join("\t"));
    }
    function visitDocuments(row, urls) {
      // Bound the number of concurrent HTML requests and outstanding files.
      var width = bulk ? 4 : 1;
      for (var offset = 0; offset < urls.length; offset += width) {
        var pending = [];
        for (var j = offset; j < urls.length && j < offset + width; j++) {
          var url = urls[j];
          if (observed[url]) { recordSuccess(row, observed[url]); continue; }
          var file = fso.BuildPath(work, "document-" + (j - offset) + ".html");
          try { pending.push({url: url, file: file, finish: startFetch(url, file)}); }
          catch (e) { recordFailure(row, url, e); }
        }
        for (var k = 0; k < pending.length; k++) {
          var request = pending[k];
          try {
            var pdf = request.finish();
            var record = documentRecord(request.url, pdf ? "" : read(request.file), pdf);
            var metadata = record.metadata, old = map[request.url];
            if (!old) added++;
            else if (old.slice(1, 6).join("\t") !== metadata.slice(1, 6).join("\t")) updated++;
            map[request.url] = metadata;
            observed[request.url] = record;
            visited++;
            recordSuccess(row, record);
          } catch (e) { recordFailure(row, request.url, e); }
        }
      }
    }

    for (var n = 0; n < rows.length; n++) {
      var row = rows[n];
      if (bulk) echo("[INFO] Product " + (n + 1) + "/" + rows.length + " " + row.slug);
      try {
        var html = fetchPage(row.url);
        var urls = matchLinks(html, "/document/");
        row.links = urls.length;
        if (!urls.length) {
          if (!bulk || !/\bclass\s*=\s*["'][^"']*\bproduct-page\b[^"']*["']/i.test(html))
            throw Error("Missing document links or product page markers: " + row.url);
          row.status = "NO_DOCUMENT_LINKS";
          empty++;
        } else {
          visitDocuments(row, urls);
          row.status = row.failed ? (row.indexed ? "PARTIAL" : "FAILED") : "OK";
        }
        if (!row.failed) complete++;
      } catch (e) { row.status = "FAILED"; failed(row, e.message); }
      if (mode !== "check" && row.indexed) save(map);
      if (bulk) {
        if (row.links) writeState(documents, detail.join("\r\n") + "\r\n");
        writeReport(rows);
      }
      echo("[INFO] " + row.slug + ": " + row.links + " document links" +
        (bulk ? ", " + row.indexed + " indexed, " + row.pdfs + " PDFs, " + row.status : ""));
    }
    if (bulk) {
      echo("Products accounted for: " + rows.length + "; complete: " + complete +
        " (including " + empty + " without document links); partial/failed: " + (rows.length - complete));
      echo("Product inventory: " + report);
      echo("Document inventory: " + documents);
    }
    echo("Documents indexed: " + visited + "; added: " + added + "; changed: " + updated + "; failed: " + failures);
    if (mode === "check") echo("Read-only check; index unchanged.");
    else if (visited) echo("Index saved: " + db);
    return failures ? 3 : 0;
  }

  var ownsWork = false;
  try {
    mkdir(temp);
    // CreateFolder fails atomically if another indexer already owns this corpus.
    if (!(host && host.work)) {
      if (fso.FolderExists(work)) throw Error("Index workspace is in use: " + work +
        ". After an interruption, remove it only once the previous indexer has stopped.");
      fso.CreateFolder(work);
      ownsWork = true;
    }
    var slugs;
    if (scope) {
      var token = scope.replace(/^https:\/\/docs\.fortinet\.com\/product\//, "").split("/")[0];
      if (!/^[a-z0-9][a-z0-9_-]*$/i.test(token)) throw Error("Invalid product: " + token);
      slugs = [token];
    } else slugs = products();
    if (mode === "products") {
      for (var i = 0; i < slugs.length; i++) echo(slugs[i]);
      echo("Products discovered: " + slugs.length);
      return 0;
    }
    return scan(slugs);
  } catch (e) { echo("[FAIL] " + clean(String(e.message))); return 3; }
  finally { if (ownsWork) fso.DeleteFolder(work, true); }
}

// WSF can include this module without triggering its standalone cscript entry.
if (typeof WScript !== "undefined" && /\.js$/i.test(WScript.ScriptName)) {
  var args = [];
  for (var i = 0; i < WScript.Arguments.length; i++) args.push(WScript.Arguments.Item(i));
  WScript.Quit(runTool(args, null));
}
