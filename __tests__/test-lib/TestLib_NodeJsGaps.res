// The gaps of rescript-nodejs (17.0.0) that only the tests need: temporary folders, copies,
// links and the mode of a file. What the check itself runs with is in src/NodeJsGaps.res. As there: nothing
// rescript-nodejs has is declared again, and a binding leaves this file when that package
// gets it.

module Fs = {
  // The folder made: the prefix with six characters after it. rescript-nodejs has only
  // the promise form (Fs.mkdtemp), and binds it to a misspelt name ("mkddtemp").
  @module("node:fs") external mkdtempSync: string => string = "mkdtempSync"

  // A folder with all that is in it. rescript-nodejs has unlinkSync, for one file, and
  // rmdirSync, for an empty folder; no rm.
  type rmOptions = {recursive: bool, force: bool}
  @module("node:fs") external rmSync: (string, rmOptions) => unit = "rmSync"

  // A copy of a file, or of a folder with all that is in it. rescript-nodejs has only
  // copyFile, the promise form for one file.
  type cpOptions = {recursive: bool}
  @module("node:fs") external cpSync: (string, string, cpOptions) => unit = "cpSync"

  // A link at `path` to `target`. rescript-nodejs has no symlink.
  @module("node:fs") external symlinkSync: (~target: string, ~path: string) => unit = "symlinkSync"

  // The mode of a file: what makes a script one that can be run. rescript-nodejs has no
  // chmod.
  @module("node:fs") external chmodSync: (string, int) => unit = "chmodSync"

  // A second name of a file, a hard link. rescript-nodejs has only the promise form.
  @module("node:fs")
  external linkSync: (~existingPath: string, ~newPath: string) => unit = "linkSync"

  // A file written by a path given as bytes, for a name that is no valid UTF-8.
  // rescript-nodejs' writeFileSync takes the path as a string only.
  @module("node:fs")
  external writeFileAtSync: (NodeJs.Buffer.t, NodeJs.Buffer.t) => unit = "writeFileSync"
}
