// JavaScript for Automation host for one bundled runTool() implementation.
// Bash passes filenames and URLs as arguments. Downloaded content is data.
ObjC.import("Foundation");
ObjC.import("stdlib");

function run(args) {
  var manager = $.NSFileManager.defaultManager;

  function checked(result, error, path) {
    if (!result) throw Error(path + ": " + ObjC.unwrap(error[0].localizedDescription));
    return result;
  }

  function pathType(path) {
    var attributes = manager.attributesOfItemAtPathError(path, null);
    if (attributes.isNil()) return "";
    return ObjC.unwrap(attributes.objectForKey($.NSFileType));
  }

  function join(base, relative) {
    // The catalogue persists Windows-style relative paths on both platforms.
    var parts = relative.replace(/\\/g, "/").split("/");
    if (parts.some(function (part) { return !part || part === "." || part === ".."; }))
      throw Error("Invalid relative path: " + relative);
    return base + "/" + parts.join("/");
  }

  function write(path, text) {
    var error = Ref();
    checked($(text).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, error), error, path);
  }

  function read(path) {
    var encoding = Ref(), error = Ref();
    var value = $.NSString.stringWithContentsOfFileUsedEncodingError(path, encoding, error);
    if (value.isNil()) {
      // Older Windows installations wrote catalogue text using the system code page.
      value = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSWindowsCP1252StringEncoding, error);
    }
    checked(!value.isNil(), error, path);
    return ObjC.unwrap(value);
  }

  function startFetch(url, output) {
    var task = $.NSTask.alloc.init;
    task.launchPath = "/usr/bin/curl";
    task.arguments = ["--disable", "--globoff", "--fail", "--silent", "--show-error",
      "--proto", "=https", "--dump-header", output + ".headers", "--connect-timeout", "15",
      "--max-time", "60", "--output", output, "--", url];
    task.launch;
    return function () {
      task.waitUntilExit;
      if (task.terminationStatus !== 0) throw Error("HTTPS request failed (" + task.terminationStatus + "): " + url);
    };
  }

  function echo(text) {
    $.NSFileHandle.fileHandleWithStandardOutput.writeData($(text + "\n").dataUsingEncoding($.NSUTF8StringEncoding));
  }

  // Use the same path and file operations as the Windows FileSystemObject.
  var fs = {
    BuildPath: join,
    GetAbsolutePathName: function (path) {
      return ObjC.unwrap($(path).stringByStandardizingPath);
    },
    GetParentFolderName: function (path) { return ObjC.unwrap($(path).stringByDeletingLastPathComponent); },
    FolderExists: function (path) { return pathType(path) === "NSFileTypeDirectory"; },
    FileExists: function (path) { return pathType(path) === "NSFileTypeRegular"; },
    CreateFolder: function (path) {
      var error = Ref();
      checked(manager.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(path, false, $({}), error), error, path);
    },
    MoveFile: function (from, to) {
      var error = Ref();
      checked(manager.moveItemAtPathToPathError(from, to, error), error, to);
    },
    DeleteFolder: function (path) {
      var error = Ref();
      checked(manager.removeItemAtPathError(path, error), error, path);
    }
  };
  try {
    var work = $.NSProcessInfo.processInfo.environment.objectForKey("DOCS_DOWNLOADER_WORK");
    var status = runTool(args, {
      work: work.isNil() ? "" : ObjC.unwrap(work),
      fs: fs, read: read, write: write, echo: echo, startFetch: startFetch,
      readLines: function (path) {
        var lines = read(path).split(/\r\n|\n|\r/);
        if (lines[lines.length - 1] === "") lines.pop();
        return lines;
      },
      writeLines: function (path, lines) { write(path, lines.length ? lines.join("\n") + "\n" : ""); },
      files: function (dir) {
        var error = Ref(), items = manager.contentsOfDirectoryAtPathError(dir, error);
        checked(!items.isNil(), error, dir);
        return ObjC.deepUnwrap(items).filter(function (name) { return fs.FileExists(dir + "/" + name); });
      }
    });
    $.exit(status);
  } catch (e) {
    echo("[FAIL] " + e.message);
    $.exit(1);
  }
}
