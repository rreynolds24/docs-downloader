// Seed a Mac-style BOM-less index, then verify its row after native Windows indexing.
var mode = WScript.Arguments.Item(0);
var fs = new ActiveXObject("Scripting.FileSystemObject");
var runtime = fs.GetAbsolutePathName(WScript.Arguments.Item(1));
var db = fs.BuildPath(runtime, "state\\docs-index.db");
var dir = fs.BuildPath(runtime, "downloads\\unclassified");
var filename = "fixture-\u65e5\u672c\u8a9e.pdf";
var row = ["https://docs.fortinet.com/document/fixture/1.0/guide", "fixture", "1.0",
  "R\u00e9sum\u00e9 \u65e5\u672c\u8a9e", "https://www.fortinet.com/example.pdf", filename, "first-seen"].join("\t");
var stream = new ActiveXObject("ADODB.Stream");
stream.Type = 2;
stream.Charset = "utf-8";
stream.Open();

if (mode === "seed") {
  stream.WriteText(row + "\r\n");
  stream.Position = 0;
  stream.Type = 1;
  stream.Position = 3; // ADO prepends a UTF-8 BOM. macOS does not.
  var binary = new ActiveXObject("ADODB.Stream");
  binary.Type = 1;
  binary.Open();
  stream.CopyTo(binary);
  binary.SaveToFile(db, 2);
  binary.Close();
  if (!fs.FolderExists(dir)) fs.CreateFolder(dir);
  fs.CreateTextFile(fs.BuildPath(dir, filename), false).Close();
} else if (mode === "verify") {
  stream.LoadFromFile(db);
  var ascii = fs.OpenTextFile(db, 1, false, 0);
  var beginsWithHeader = ascii.Read(1) === "#";
  ascii.Close();
  if (!beginsWithHeader || stream.ReadText().indexOf(row + "\r\n") < 0) {
    WScript.Echo("[FAIL] Windows indexing changed the UTF-8 fixture metadata.");
    WScript.Quit(1);
  }
  WScript.Echo("[PASS] Windows preserved macOS UTF-8 metadata.");
} else {
  WScript.Quit(2);
}
stream.Close();
