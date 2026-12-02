// Both hosts run the production indexer with the same offline catalogue and transport.
function run() {
  var origin = "https://docs.fortinet.com", runtime = "fixture-runtime";
  var catalogue = origin + "/products", products = origin + "/product/";
  var index = runtime + "/state/docs-index.db", report = runtime + "/state/product-inventory.tsv";
  var details = runtime + "/state/product-documents.tsv";
  var pages = {}, files = {}, requests = {}, unexpected = [], messages = [];
  var directories = {}, redirects = {};
  function has(map, key) { return Object.prototype.hasOwnProperty.call(map, key); }
  function expect(condition, message) {
    if (!condition) throw Error(message + "\n" + messages.join("\n"));
  }
  var host = {
    fs: {
      GetAbsolutePathName: function (path) { return path; },
      BuildPath: function (parent, child) { return parent + "/" + child; },
      GetParentFolderName: function (path) { return path.slice(0, path.lastIndexOf("/")); },
      FileExists: function (path) { return has(files, path); },
      FolderExists: function (path) { return path === runtime || has(directories, path); },
      CreateFolder: function (path) {
        if (has(directories, path)) throw Error("Directory already exists: " + path);
        directories[path] = true;
      },
      DeleteFolder: function (path) {
        if (!has(directories, path)) throw Error("Directory does not exist: " + path);
        var prefix = path + "/";
        for (var file in files) if (file.indexOf(prefix) === 0) delete files[file];
        for (var dir in directories) if (dir === path || dir.indexOf(prefix) === 0) delete directories[dir];
      }
    },
    echo: function (message) { messages.push(message); },
    read: function (path) { return files[path]; },
    write: function (path, text) { files[path] = text; },
    fetch: function (url, destination) {
      requests[url] = (requests[url] || 0) + 1;
      if (has(redirects, url)) {
        files[destination] = "";
        files[destination + ".headers"] = "HTTP/2 302\r\nLocation: " + redirects[url] + "\r\n\r\n";
        return;
      }
      files[destination + ".headers"] = "HTTP/2 200\r\nContent-Type: text/html\r\n\r\n";
      if (!has(pages, url)) {
        unexpected.push(url);
        throw Error("Unexpected HTTP request " + url);
      }
      if (pages[url] === null) throw Error("Fixture connection failure " + url);
      files[destination] = pages[url];
    }
  };
  function link(path, className) {
    return '<a class="' + className + '" href="' + path + '">fixture link</a>';
  }
  function cataloguePage(slugs) {
    var links = [];
    for (var i = 0; i < slugs.length; i++) links.push(link("/product/" + slugs[i], "products-link"));
    return '<title>All Products | Fortinet Document Library</title><main id="main"><div class="products-page">' +
      links.join("\n") + "</div></main>";
  }
  function productPage(slug, links) {
    return '<title>' + slug + ' | Fortinet Document Library</title><main id="main"><div class="product-page">' +
      '<h1 class="product-hero-title">' + slug + "</h1>" + links + "</div></main>";
  }
  function documentPage(title, pdf) {
    return '<title>' + title + '</title><main id="main"><article class="reader__page">' +
      (pdf ? '<a id="reader-pdf" href="' + pdf + '">PDF</a>' : '') + "</article></main>";
  }
  function attachmentsPage(title, urls) {
    var links = [];
    for (var i = 0; i < urls.length; i++) links.push(link(urls[i], "download-row__name"));
    return '<title>' + title + '</title><main id="main"><div class="download-view">' +
      links.join("\n") + "</div></main>";
  }
  function detail(product, path, title, pdf, status) {
    return [product, origin + path, title, pdf, status].join("\t");
  }
  function expectDetails(expected) {
    expect(has(files, details), "Missing per-product document inventory");
    var lines = files[details].replace(/\r?\n$/, "").split(/\r?\n/);
    expect(lines.shift() === "product\tdocument_url\ttitle\tpdf_url\tstatus", "Unexpected detail columns");
    expect(lines.sort().join("\n") === expected.sort().join("\n"), "Wrong current document associations: " + lines.join("\n"));
  }
  function inventory() {
    messages = [];
    requests = {};
    var code = runTool(["inventory-all", runtime], host);
    expect(unexpected.length === 0, "Only supported documentation HTML may be fetched: " + unexpected.join(", "));
    return code;
  }
  function reportRows() {
    expect(has(files, report), "Missing product inventory report");
    var rows = {}, lines = files[report].split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
      var row = lines[i].split("\t");
      if (!row[0] || row[0].charAt(0) === "#" || row[0] === "product") continue;
      expect(!has(rows, row[0]), "Duplicate product in report: " + row[0]);
      expect(row[1] === products + row[0], "Incorrect product URL for " + row[0]);
      rows[row[0]] = row.slice(2).join("|");
    }
    return rows;
  }

  var alpha = "/document/alpha/1.2/guide", htmlOnly = "/document/alpha/1.2/release-notes";
  var beta = "/document/beta/3.4/manual", pdf = "https://www.fortinet.com/files/beta.pdf";
  var attachment = "https://fortinetweb.s3.amazonaws.com/docs.fortinet.com/v2/attachments/example/";
  var first = attachment + "first.pdf", second = attachment + "second.pdf";
  var alphaLinks = link(alpha, "product-card-doc-link") + link(origin + alpha, "product-card-doc-link") +
    link(htmlOnly, "product-card-doc-link");
  pages[catalogue] = cataloguePage(["alpha", "alpha", "empty", "beta"]);
  pages[products + "alpha"] = productPage("alpha", alphaLinks);
  pages[products + "empty"] = productPage("empty", "");
  pages[products + "beta"] = productPage("beta", link(beta, "product-card-doc-link") +
    link(alpha + "#reference", "product-card-doc-link"));
  pages[origin + alpha] = attachmentsPage("Alpha Guide", [first, first, attachment + "worksheet.xlsx", second]);
  pages[origin + htmlOnly] = attachmentsPage("Release Notes", []);
  pages[origin + beta] = documentPage("Beta Manual", pdf);

  expect(inventory() === 0, "Complete catalogue should succeed");
  var rows = reportRows();
  expect(rows.alpha === "OK|2|2|2|0" && rows.beta === "OK|2|2|3|0", "Incorrect complete report");
  expect(rows.empty === "NO_DOCUMENT_LINKS|0|0|0|0", "Empty product page was not recognized");
  expect(requests[products + "alpha"] === 1 && requests[origin + alpha] === 1, "Duplicate links were fetched");
  var db = files[index];
  expect(db.indexOf(origin + alpha + "\talpha\t1.2\tAlpha Guide") >= 0, "Missing document identity or title");
  expect(db.indexOf(first + "\tfirst.pdf\t") >= 0 && db.indexOf(second) < 0, "Incorrect primary PDF in legacy index");
  expectDetails([
    detail("alpha", alpha, "Alpha Guide", first, "INDEXED"),
    detail("alpha", alpha, "Alpha Guide", second, "INDEXED"),
    detail("alpha", htmlOnly, "Release Notes", "", "INDEXED"),
    detail("beta", beta, "Beta Manual", pdf, "INDEXED"),
    detail("beta", alpha, "Alpha Guide", first, "INDEXED"),
    detail("beta", alpha, "Alpha Guide", second, "INDEXED")
  ]);
  expect(db.indexOf(origin + htmlOnly + "\talpha\t1.2\tRelease Notes") >= 0, "Missing HTML-only document");

  // The catalogue changes between runs, and three distinct failure cases precede a healthy product.
  var missing = "/document/alpha/1.2/unavailable";
  pages[catalogue] = cataloguePage(["alpha", "offline", "broken-markup", "new-product"]);
  pages[products + "alpha"] = productPage("alpha", alphaLinks + link(missing, "product-card-doc-link"));
  pages[origin + alpha] = attachmentsPage("Alpha Guide", [second]);
  pages[origin + missing] = "<html><title>Service announcement</title></html>";
  pages[origin + htmlOnly] = null;
  pages[products + "offline"] = null;
  pages[products + "broken-markup"] = "<html><title>Unexpected content</title></html>";
  var newDoc = "/document/new-product/4.0/new-guide";
  pages[products + "new-product"] = productPage("new-product", link(newDoc, "product-card-doc-link"));
  pages[origin + newDoc] = documentPage("New Guide", "");

  // Simulate native parallel fetches. An unavailable reader fails when the job is collected.
  var failedCompletion = false;
  host.startFetch = function (url, destination) {
    var failure;
    try { host.fetch(url, destination); }
    catch (error) { failure = error; }
    return function () {
      if (url === origin + htmlOnly) failedCompletion = true;
      if (failure) throw failure;
    };
  };
  expect(inventory() === 3, "Partial catalogue should return failure");
  expect(failedCompletion, "The unavailable reader was not handled by a fetch completion");
  rows = reportRows();
  expect(rows.alpha === "PARTIAL|3|1|1|2", "Incorrect partly inventoried product totals");
  expect(rows.offline === "FAILED|0|0|0|1" && rows["broken-markup"] === "FAILED|0|0|0|1", "Missing failures");
  expect(rows["new-product"] === "OK|1|1|0|0" && !has(rows, "beta"), "Inventory used an obsolete product list");
  expect(files[index].indexOf(origin + htmlOnly + "\talpha\t1.2\tRelease Notes") >= 0, "An unavailable reader lost its metadata");
  expect(files[index].indexOf(origin + beta + "\t") >= 0, "Earlier document metadata was lost");
  expect(files[index].indexOf(origin + newDoc + "\t") >= 0, "Inventory stopped before later products");

  expectDetails([
    detail("alpha", alpha, "Alpha Guide", second, "INDEXED"),
    detail("alpha", htmlOnly, "", "", "UNRESOLVED"),
    detail("alpha", missing, "", "", "UNRESOLVED"),
    detail("new-product", newDoc, "New Guide", "", "INDEXED")
  ]);
  var previousReport = files[report], previousIndex = files[index], previousDetails = files[details];
  pages[catalogue] = "<html><title>Maintenance</title></html>";
  expect(inventory() === 3, "Missing catalogue markers should return failure");
  expect(files[report] === previousReport && files[index] === previousIndex && files[details] === previousDetails, "Failed discovery replaced prior results");

  // HTML redirects can lead to another reader or directly to an attachment.
  var base = "/document/moved/1.0/", moved = base + "old-reader", direct = base + "direct-guide";
  var offsite = base + "offsite", asset = base + "image", rawPdf = base + "body.pdf";
  pages[catalogue] = cataloguePage(["moved"]);
  pages[products + "moved"] = productPage("moved", link(moved, "") + link(direct, "") +
    link(offsite, "") + link(asset, "") + link(rawPdf, ""));
  redirects[origin + moved] = "new-reader";
  redirects[origin + direct] = first;
  redirects[origin + offsite] = "https://external.example/unknown.pdf";
  redirects[origin + asset] = "/images/file.png";
  pages[origin + base + "new-reader"] = documentPage("Moved Guide", "");
  expect(inventory() === 3, "Unsafe redirects should report incomplete inventory");
  expect(requests[origin + base + "new-reader"] === 1, "Relative reader redirect was not resolved");
  var movedDetails = files[details].split(/\r?\n/), recorded = false;
  for (var n = 0; n < movedDetails.length; n++) {
    var fields = movedDetails[n].split("\t");
    if (fields[1] === origin + direct && fields[3] === first && fields[4] === "INDEXED") recorded = true;
  }
  expect(recorded && files[index].indexOf(first + "\tfirst.pdf\t") >= 0, "Direct PDF redirect missing from metadata");
  return "[PASS] Dynamic catalogue inventory, partial failures and metadata-only retrieval";
}

if (typeof WScript !== "undefined") {
  try {
    WScript.Echo(run());
  } catch (error) {
    WScript.Echo("[FAIL] " + error.message);
    WScript.Quit(1);
  }
}
