// Shared Fortinet HTML and sitemap parser. The Windows CLI uses cscript directly.
// Usage:
//   cscript //nologo scripts\fortinet-parser.js solution <html> <out>
//   cscript //nologo scripts\fortinet-parser.js hubs <html> <out>
//   cscript //nologo scripts\fortinet-parser.js ordering-guides <html> <out>
//   cscript //nologo scripts\fortinet-parser.js readerpdf <html> <out>
//   cscript //nologo scripts\fortinet-parser.js sitemap-index <xml> <out>
//   cscript //nologo scripts\fortinet-parser.js sitemap <xml> <out> <category-path>
//   cscript //nologo scripts\fortinet-parser.js kb-categories <html> <out>

function runTool(args, host) {
  if (args.length < 3) {
    host.echo("Usage: fortinet-parser.js <mode> <input> <output> [filter]");
    return 2;
  }

  var mode = String(args[0]).toLowerCase();
  var input = args[1];
  var output = args[2];
  var filter = args.length > 3 ? String(args[3]).toLowerCase() : "";

  function decode(s) {
    return String(s)
      .replace(/&amp;/gi, "&")
      .replace(/&quot;/gi, '"')
      .replace(/&#39;/gi, "'")
      .replace(/\\\//g, "/");
  }

  function uniqPush(out, seen, value) {
    var k = value.toLowerCase();
    if (!seen[k]) {
      seen[k] = true;
      out.push(value);
    }
  }

  var s = host.read(input);
  var out = [];
  var seen = {};
  var m, re;

  if (mode === "solution" || mode === "product") {
    re = /<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/ig;
    while ((m = re.exec(s)) !== null) {
      var href = decode(m[1]);
      var lower = href.toLowerCase();

      if (lower.indexOf("/document/") === 0) {
        uniqPush(out, seen, (mode === "product" ? "" : "DOC|") + "https://docs.fortinet.com" + href);
      } else if (lower.indexOf("https://docs.fortinet.com/document/") === 0) {
        uniqPush(out, seen, (mode === "product" ? "" : "DOC|") + href);
      } else if (mode === "solution" &&
        lower.indexOf("https://www.fortinet.com/") === 0 &&
        lower.indexOf(".pdf") > 0
      ) {
        uniqPush(out, seen, "PDF|" + href);
      } else if (mode === "solution" &&
        lower.indexOf("https://fortinetweb.s3.amazonaws.com/") === 0 &&
        lower.indexOf(".pdf") > 0
      ) {
        uniqPush(out, seen, "PDF|" + href);
      }
    }
  } else if (mode === "ordering-guides") {
    // Ordering Guides portal: only explicitly linked Fortinet-hosted PDFs
    // or Fortinet Document Library reader pages are in scope.
    re = /<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>/ig;
    while ((m = re.exec(s)) !== null) {
      var link = decode(m[1]).replace(/\\u002f/gi, "/").replace(/\\\\/g, "");
      var low = link.toLowerCase();
      if (low.indexOf("/document/") === 0) {
        uniqPush(out, seen, "DOC|https://docs.fortinet.com" + link);
      } else if (low.indexOf("https://docs.fortinet.com/document/") === 0) {
        uniqPush(out, seen, "DOC|" + link);
      } else {
        if (low.indexOf("/content/dam/fortinet/") === 0) link = "https://www.fortinet.com" + link;
        low = link.toLowerCase();
        if (/^https:\/\/(www\.)?fortinet\.com\//i.test(link) && /\.pdf(?:[?#]|$)/i.test(link)) {
          uniqPush(out, seen, "PDF|" + link);
        } else if (/^https:\/\/fortinetweb\.s3\.amazonaws\.com\//i.test(link) && /\.pdf(?:[?#]|$)/i.test(link)) {
          uniqPush(out, seen, "PDF|" + link);
        }
      }
    }
  } else if (mode === "hubs") {
    re = /<a\b([^>]*)>/ig;
    while ((m = re.exec(s)) !== null) {
      var tag = m[0];
      if (!/data-analytics\s*=\s*["']solution-hubs["']/i.test(tag)) continue;
      var hm = /href\s*=\s*["']([^"']+)["']/i.exec(tag);
      if (!hm) continue;
      var h = decode(hm[1]);
      if (h.indexOf("/") === 0) h = "https://docs.fortinet.com" + h;
      if (h.toLowerCase().indexOf("https://docs.fortinet.com/") === 0) {
        uniqPush(out, seen, h);
      }
    }
  } else if (mode === "readerpdf") {
    re = /<a\b[^>]*\bid\s*=\s*["']reader-pdf["'][^>]*>/ig;
    m = re.exec(s);
    if (m) {
      var rm = /href\s*=\s*["']([^"']+)["']/i.exec(m[0]);
      if (rm) out.push(decode(rm[1]));
    } else {
      re = /<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*\bid\s*=\s*["']reader-pdf["'][^>]*>/ig;
      m = re.exec(s);
      if (m) out.push(decode(m[1]));
    }
  } else if (mode === "sitemap-index") {
    re = /<loc>([^<]+)<\/loc>/ig;
    while ((m = re.exec(s)) !== null) {
      var loc = decode(m[1]);
      if (/sitemap-topics-\d+\.xml$/i.test(loc)) uniqPush(out, seen, loc);
    }
  } else if (mode === "sitemap") {
    var blocks = s.split(/<url>/i);
    for (var bi = 1; bi < blocks.length; bi++) {
      var end = blocks[bi].indexOf("</url>");
      var block = end >= 0 ? blocks[bi].substring(0, end) : blocks[bi];
      var lm = /<loc>([^<]+)<\/loc>/i.exec(block);
      if (!lm) continue;
      var url = decode(lm[1]);
      if (filter && url.toLowerCase().indexOf(filter) < 0) continue;
      var dm = /<lastmod>([^<]+)<\/lastmod>/i.exec(block);
      var lastmod = dm ? decode(dm[1]) : "-";
      var im = /-(\d+)$/.exec(url);
      var articleId = im ? im[1] : "-";
      uniqPush(out, seen, url + "|" + lastmod + "|" + articleId);
    }
  } else if (mode === "kb-categories") {
    re = /<article\b[^>]*knowledge-base__card[\s\S]*?<\/article>/ig;
    while ((m = re.exec(s)) !== null) {
      var block = m[0];
      var am = /<a\b[^>]*>/i.exec(block);
      var tm = /<h3\b[^>]*>([^<]+)<\/h3>/i.exec(block);
      if (!am || !tm || !/\bcard_url\b/i.test(am[0])) continue;
      var um = /href\s*=\s*["']([^"']+)["']/i.exec(am[0]);
      if (!um) continue;
      var u = decode(um[1]);
      var title = decode(tm[1]).replace(/\|/g, "/");
      if (u.toLowerCase().indexOf("https://community.fortinet.com/") === 0) {
        uniqPush(out, seen, title + "|" + u);
      }
    }
  } else {
    host.echo("Unknown mode: " + mode);
    return 2;
  }

  host.writeLines(output, out);
  return out.length > 0 ? 0 : 1;
}

// Preserve the standalone cscript entry point used by existing installations.
if (typeof WScript !== "undefined") {
  var args = [];
  for (var i = 0; i < WScript.Arguments.length; i++) args.push(WScript.Arguments.Item(i));
  var fso = new ActiveXObject("Scripting.FileSystemObject");
  WScript.Quit(runTool(args, {
    echo: function (text) { WScript.Echo(text); },
    read: function (path) {
      var file = fso.OpenTextFile(path, 1, false, -2);
      var text = file.ReadAll();
      file.Close();
      return text;
    },
    writeLines: function (path, lines) {
      var file = fso.CreateTextFile(path, true, false);
      for (var i = 0; i < lines.length; i++) file.WriteLine(lines[i]);
      file.Close();
    }
  }));
}
