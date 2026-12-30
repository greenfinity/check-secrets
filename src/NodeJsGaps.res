// The gaps of rescript-nodejs (17.0.0): the Node bindings the check runs with and that
// package does not have, or types otherwise than Node behaves. Everything it has is used
// from `NodeJs.*` (NodeJs.Fs, NodeJs.Buffer, NodeJs.Path, NodeJs.ChildProcess,
// NodeJs.Stream, NodeJs.Process), never declared again here or in another file. This is
// the one module of src/ that declares a Node external; what only the tests need is in
// __tests__/test-lib/TestLib_NodeJsGaps.res. A binding goes away from either when
// rescript-nodejs gets it.
//
// Every binding here and in rescript-nodejs is of a module of Node itself: the compiled
// files import nothing of rescript-nodejs, which is a dependency of the build only.

module Util = {
  // Node's parser of env files: the variables of a file's text. rescript-nodejs has no
  // binding of it.
  @module("node:util") external parseEnv: string => dict<string> = "parseEnv"
}

module Buffer = {
  // Whether these bytes are valid UTF-8, all of them. rescript-nodejs has no binding of it.
  @module("node:buffer") external isUtf8: NodeJs.Buffer.t => bool = "isUtf8"
}

module Fs = {
  // A file read by a path given as bytes: a file's name is bytes for the system, and not
  // always valid UTF-8. rescript-nodejs' readFileSync takes the path as a string only.
  @module("node:fs") external readFileAtSync: NodeJs.Buffer.t => NodeJs.Buffer.t = "readFileSync"

  // The path of a file or folder with every link on the way to it followed: two paths
  // name one file or folder when this is the same for both. rescript-nodejs has no
  // binding of it.
  @module("node:fs") external realpathSync: string => string = "realpathSync"

  // What a path leads to, every link followed: its mode says whether it can be run.
  // rescript-nodejs has lstatSync only, which tells of a link itself.
  @module("node:fs") external statSync: string => NodeJs.Fs.Stats.t = "statSync"

  // The mode of a file: what makes a script one that can be run. rescript-nodejs has
  // only the promise form.
  @module("node:fs") external chmodSync: (string, int) => unit = "chmodSync"
}

module Os = {
  // The system's empty file, the null device: /dev/null, or its like on Windows.
  // rescript-nodejs has no binding of it.
  @module("node:os") external devNull: string = "devNull"
}

module Error = {
  // The code of a system error (ENOENT, EISDIR, EACCES); an error of another kind has
  // none. rescript-nodejs types it as a string that is always there.
  @get @return(nullable) external code: JsExn.t => option<string> = "code"
}

module ChildProcess = {
  // A command run to its end. rescript-nodejs' options have no maxBuffer, and its result
  // says that the status and the outputs are always there: for a command that did not
  // start Node gives null for all three, and sets `error`. Without `env` the command has
  // the environment of this process; `input` is what it reads on its standard input.
  type spawnSyncOptions = {
    cwd: string,
    maxBuffer: int,
    env?: dict<string>,
    input?: NodeJs.Buffer.t,
  }
  type spawnSyncResult = {
    status: Nullable.t<int>,
    stdout: Nullable.t<NodeJs.Buffer.t>,
    stderr: Nullable.t<NodeJs.Buffer.t>,
    error: Nullable.t<JsExn.t>,
  }
  @module("node:child_process")
  external spawnSync: (string, array<string>, spawnSyncOptions) => spawnSyncResult = "spawnSync"

  // A command whose output arrives piece by piece. rescript-nodejs types `stdio` as one
  // string for the three streams; here each has its own. The events of the child and of
  // its streams are rescript-nodejs' (NodeJs.ChildProcess.onClose, NodeJs.Stream).
  type spawnOptions = {cwd: string, stdio: array<string>, env: dict<string>}
  @module("node:child_process")
  external spawn: (string, array<string>, spawnOptions) => NodeJs.ChildProcess.t = "spawn"
}

module Process = {
  // The process itself, Node's global. rescript-nodejs' `NodeJs.Process.process` is the
  // module "process" as a whole, which can be read and called but not set: an assignment
  // to it throws.
  @val external process: NodeJs.Process.t = "process"

  // The status the process ends with, once it has nothing left to do. rescript-nodejs
  // can read it only.
  @set external setExitCode: (NodeJs.Process.t, int) => unit = "exitCode"
}
