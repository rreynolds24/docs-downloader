// Shared documentation metadata index (Windows Script Host and macOS JXA).
// Does not download any PDFs; only HTTPS HTML pages are retrieved with inbox curl.exe.
// Usage: cscript //nologo scripts\docs-index.js <products|index|check|status|reconcile> <runtime> [product|--preview]
function runTool(args, host) {
  var mode = String(args[0] || "").toLowerCase();
  var fso = host ? host.fs : new ActiveXObject("Scripting.FileSystemObject");
  function echo(text) {
    if (host) host.echo(text);
    else WScript.Echo(text);
  }
  if (args.length < 2 || !/^(products|index|check|status|reconcile)$/.test(mode)) {
    echo("Usage: docs-index.js <products|index|check|status|reconcile> <runtime> [product|--preview]");
    return 2;
  }
  var runtime = fso.GetAbsolutePathName(String(args[1]));
  var scope = String(args[2] || "");
  var db = fso.BuildPath(fso.BuildPath(runtime, "state"), "docs-index.db");
  var temp = fso.BuildPath(runtime, "temp");

  function mkdir(path) {
    if (fso.FolderExists(path)) return;
    var parent = fso.GetParentFolderName(path);
    if (parent && !fso.FolderExists(parent)) mkdir(parent);
    fso.CreateFolder(path);
  }
  function read(path) {
    if (!fso.FileExists(path)) return "";
    if (host) return host.read(path);
    var file = fso.OpenTextFile(path, 1, false, -2);
    var text = file.AtEndOfStream ? "" : file.ReadAll();
    file.Close();
    return text;
  }
  function clean(s){return String(s||"").replace(/[\r\n\t|]/g," ").replace(/^\s+|\s+$/g,"");}
  function uniq(a){var seen={},out=[];for(var i=0;i<a.length;i++){var k=a[i].toLowerCase();if(!seen[k]){seen[k]=true;out.push(a[i]);}}return out;}
  function matchLinks(html,path){var found=[],re=/<a\b[^>]*>/ig,m;while((m=re.exec(html))!==null){var h=m[0].match(/\bhref\s*=\s*["']([^"']+)["']/i);if(!h)continue;var v=h[1].replace(/&amp;/g,"&");if(v.indexOf(path)===0)found.push("https://docs.fortinet.com"+v);else if(v.indexOf("https://docs.fortinet.com"+path)===0)found.push(v.split(/[?#]/)[0]);}return uniq(found);}
  function pdfLink(html){var m,re=/<a\b[^>]*>/ig;while((m=re.exec(html))!==null){if(!/\bid\s*=\s*["']reader-pdf["']/i.test(m[0]))continue;var h=m[0].match(/\bhref\s*=\s*["']([^"']+)["']/i);if(h&&/^https:\/\//i.test(h[1]))return h[1].replace(/&amp;/g,"&");}return "";}
  function fetch(url){if(!/^https:\/\/docs\.fortinet\.com\/(?:products$|product\/|document\/)/i.test(url))throw Error("Unapproved URL: "+url);
    mkdir(temp);var out=fso.BuildPath(temp,"docs-index-page.html");
    if (host) { host.fetch(url,out); return read(out); }
    var shell=new ActiveXObject("WScript.Shell");
    var cmd='cmd.exe /d /c curl.exe --ssl-revoke-best-effort -L --fail --silent --show-error --connect-timeout 15 --max-time 60 --proto "=https" --proto-redir "=https" "'+url+'" -o "'+out+'"';
    var rc=shell.Run(cmd,0,true);if(rc!==0)throw Error("HTTPS request failed: "+url+" ("+rc+")");
    return read(out);
  }
  function title(html){var m=html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);return clean(m?m[1].replace(/<[^>]*>/g,""):"");}
  function load(){var map={},lines=read(db).split(/\r?\n/);for(var i=0;i<lines.length;i++){if(!lines[i]||lines[i].charAt(0)==="#")continue;var f=lines[i].split("\t");if(f.length>=7)map[f[0]]=f;}return map;}
  function save(map) {
    mkdir(fso.GetParentFolderName(db));
    var keys = [], lines = ["#docs-index-v1\turl\tproduct\tversion\ttitle\tpdf_url\tpdf_filename\tlast_seen"];
    for (var key in map) if (map.hasOwnProperty(key)) keys.push(key);
    keys.sort();
    for (var i = 0; i < keys.length; i++) lines.push(map[keys[i]].join("\t"));
    var text = lines.join("\r\n") + "\r\n";
    if (host) {
      host.write(db, text);
    } else {
      var pending = db + ".new";
      var file = fso.CreateTextFile(pending, true, false);
      file.Write(text);
      file.Close();
      if (fso.FileExists(db)) fso.DeleteFile(db, true);
      fso.MoveFile(pending, db);
    }
  }
  function fields(url,html){var m=url.match(/^https:\/\/docs\.fortinet\.com\/document\/([^\/]+)\/([^\/]+)\//i);if(!m)return null;var pdf=pdfLink(html),name=pdf?decodeURIComponent(pdf.split(/[?#]/)[0].split("/").pop()):"";return [url,clean(m[1]),clean(m[2]),title(html),clean(pdf),clean(name),new Date().toUTCString()];}
  function products(){var html=fetch("https://docs.fortinet.com/products");var list=matchLinks(html,"/product/"),out=[];for(var i=0;i<list.length;i++){var m=list[i].match(/^https:\/\/docs\.fortinet\.com\/product\/([^\/?#]+)(?:\/|$)/);if(m)out.push(m[1]);}return uniq(out);}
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
  try{
    var ps=scope? [scope.replace(/^https:\/\/docs\.fortinet\.com\/product\//,"").split("/")[0]]:products();
    if (!ps.length) throw Error("No product links found in the Fortinet catalogue.");
    if(mode==="products"){for(var i=0;i<ps.length;i++)echo(ps[i]);echo("Products discovered: "+ps.length);return 0;}
    var map=load(),added=0,updated=0,fail=0,visited=0;
    for(var i=0;i<ps.length;i++){var p=ps[i], docUrls=[];if(!/^[a-z0-9][a-z0-9-]*$/i.test(p)){echo("[WARN] Unsafe product token: "+p);fail++;continue;}
      try{docUrls=matchLinks(fetch("https://docs.fortinet.com/product/"+p),"/document/");
        if (!docUrls.length) throw Error("No document links found for " + p);
        for(var j=0;j<docUrls.length;j++){var url=docUrls[j];try{var r=fields(url,fetch(url));if(!r)continue;visited++;if(!map[url])added++;else if(map[url].slice(1,6).join("|")!==r.slice(1,6).join("|"))updated++;map[url]=r;}catch(ex){fail++;echo("[WARN] "+clean(String(ex.message)));}}
      }catch(e){fail++;echo("[WARN] "+clean(String(e.message)));}
      if(mode==="index" && docUrls.length)save(map);
      echo("[INFO] "+p+": "+docUrls.length+" document links");
    }
    echo("Documents indexed: "+visited+"; added: "+added+"; changed: "+updated+"; failed: "+fail);
    if(mode==="index")echo("Index saved: "+db);else echo("Read-only check; index unchanged.");
    return fail?3:0;
  }catch(e){echo("[FAIL] "+clean(String(e.message)));return 3;}
}

if (typeof WScript !== "undefined") {
  var args = [];
  for (var i = 0; i < WScript.Arguments.length; i++) args.push(WScript.Arguments.Item(i));
  WScript.Quit(runTool(args, null));
}
