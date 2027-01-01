// The git commands of check-secrets. A git that fails is no answer: each gives an Error
// with the reason, which the tool reports as "could not look", never as "no".
//
// Each takes the environment git runs with. None: that of the check's own process, which
// is how the command runs it. Some: these variables and no other, which is how a test
// keeps the configuration, the language and the GIT_DIR of the machine out of git. It
// has no default, so that no caller leaves it out without saying so. Two variables of
// either are not handed on to git as they are (`given` below).
//
// Where the repository, its working tree and its index are, git is told by variables of
// the environment as well: CheckSecrets_Worktrees reads them once, and gives the
// environment in which they are absolute paths.
type environment = option<dict<string>>

// What git is asked with every time, so that neither the git configuration of the person
// who runs the check (of the system, of the user, of the repository, or of the
// environment: GIT_CONFIG_COUNT, GIT_CONFIG_PARAMETERS) nor a variable of the environment
// decides what git shows. A setting that a command has an option for is pinned by that
// option, where the command is made (CheckSecrets_Modes); these are the ones that have
// none, or that hold for every command:
//   --no-replace-objects           a replace ref (git replace) shows another commit, tree
//                                  or file in the place of the one that is there, and
//                                  that is pushed.
//   core.quotePath=false           the name of a file is shown as it is, and not with its
//                                  bytes outside ASCII written as numbers.
//   log.showRoot=true              the changes of a root commit are shown.
//   diff.suppressBlankEmpty=false  an unchanged empty line of a diff has its mark, a
//                                  space, as every other line has one (CheckSecrets_Diff).
//   advice.graftFileDeprecated=false
//                                  git says no word about a file of grafts, which the
//                                  check itself names (`given` below): a word of git's on
//                                  its standard error is taken for a list that is not
//                                  whole (`whole` below).
// What is given on the command line goes before every configuration, that of the
// environment too. Two things have no option, and are taken care of in the environment
// git gets (`given` below).
let pinned = [
  "--no-replace-objects",
  "-c",
  "core.quotePath=false",
  "-c",
  "log.showRoot=true",
  "-c",
  "diff.suppressBlankEmpty=false",
  "-c",
  "advice.graftFileDeprecated=false",
]

// The variables of an environment: those given, or those of the check's own process.
let variables = (environment: environment) =>
  environment->Option.getOr(NodeJsGaps.Process.process->NodeJs.Process.env)

// Whether a variable is set there, to more than nothing.
let has = (environment, name) =>
  environment->variables->Dict.get(name)->Option.mapOr(false, value => value != "")

// The same environment without the variables of these names.
let without = (environment, names): environment =>
  environment
  ->variables
  ->Dict.toArray
  ->Array.filter(((name, _)) => !(names->Array.includes(name)))
  ->Dict.fromArray
  ->Some

%%private(
  // The name of the git command, for a message.
  let command = args => args->Array.get(0)->Option.getOr("")

  // Why git failed, out of what it wrote about it: the first line that says so (`fatal:`,
  // `error:`). Before that line git may write hints and warnings, which are no reason: it
  // writes one about the file of grafts the check itself names (`given` below). When no
  // line says so, the first line that is none of those, or else the first line.
  let reasonIn = text => {
    let lines = text->String.trim->String.split("\n")
    lines
    ->Array.find(line => /^(fatal|error):/->RegExp.test(line))
    ->Option.orElse(lines->Array.find(line => !(/^(hint|warning):/->RegExp.test(line))))
    ->Option.orElse(lines->Array.get(0))
    ->Option.getOr("")
  }

  // The first line of what git wrote, where any word of it is the matter.
  let firstLine = text => text->String.trim->String.split("\n")->Array.get(0)->Option.getOr("")

  // The variables git is given: those of the environment, but for two that decide what
  // git shows and that no option goes before.
  //   GIT_DIFF_OPTS   the number of unchanged lines around a change, which git takes from
  //                   it even when an option says another (--unified): it is taken out.
  //   GIT_GRAFT_FILE  a file of grafts, which gives commits other parents than they have
  //                   (.git/info/grafts when the variable is not set): a range is then
  //                   read with commits missing that are in it, and that are pushed. It
  //                   is set to the system's empty file, so that there is no graft.
  let given = environment => {
    let variables = environment->variables->Dict.copy
    variables->Dict.delete("GIT_DIFF_OPTS")
    variables->Dict.set("GIT_GRAFT_FILE", NodeJsGaps.Os.devNull)
    variables
  }
)

// How a git command ended: its status, None when it did not start or a signal ended it,
// and what it wrote: as text, and the standard output as the bytes it is too.
type ran = {status: option<int>, stdout: string, stderr: string, bytes: NodeJs.Buffer.t}

%%private(
  let run = (cwd, args, ~environment: environment, ~input=?) => {
    let result = NodeJsGaps.ChildProcess.spawnSync(
      "git",
      pinned->Array.concat(args),
      {
        cwd,
        maxBuffer: 1 << 30,
        env: environment->given,
        input: ?(input->Option.map(text => text->NodeJs.Buffer.fromString)),
      },
    )
    let text = buffer =>
      buffer->Nullable.toOption->Option.mapOr("", buffer => buffer->NodeJs.Buffer.toString)
    {
      status: result.error->Nullable.toOption->Option.isSome
        ? None
        : result.status->Nullable.toOption,
      stdout: result.stdout->text,
      stderr: result.stderr->text,
      bytes: result.stdout->Nullable.toOption->Option.getOr(NodeJs.Buffer.alloc(0)),
    }
  }

  let failed = (args, {stderr}) => Error(
    `git ${args->command} failed${stderr == "" ? "" : `: ${stderr->reasonIn}`}`,
  )
)

// What a git command that must succeed wrote, as bytes.
let bytes = (cwd, args, ~environment: environment) => {
  let ran = run(cwd, args, ~environment)
  ran.status == Some(0) ? Ok(ran.bytes) : args->failed(ran)
}

// The same as text.
let output = (cwd, args, ~environment: environment) => {
  let ran = run(cwd, args, ~environment)
  ran.status == Some(0) ? Ok(ran.stdout) : args->failed(ran)
}

// A setting of git's configuration that names a path, as git reads it (a `~` at its
// beginning is the home folder): None when it is not set, which git says with a status
// of its own, 1.
let pathSetting = (cwd, name, ~environment: environment) => {
  let args = ["config", "--type=path", "--get", name]
  let ran = run(cwd, args, ~environment)
  switch ran.status {
  | Some(0) => Ok(Some(ran.stdout->String.replaceRegExp(/\r?\n$/, "")))
  | Some(1) => Ok(None)
  | _ => args->failed(ran)
  }
}

// Whether a rule of the repository ignores this path: git says so with a status of its
// own, 0 for one it ignores and 1 for one it does not. A path that is tracked is none
// git ignores, whatever the rules say.
let ignores = (cwd, path, ~environment: environment) => {
  let args = ["check-ignore", "-q", "--", path]
  let ran = run(cwd, args, ~environment)
  switch ran.status {
  | Some(0) => Ok(true)
  | Some(1) => Ok(false)
  | _ => args->failed(ran)
  }
}

// The output of a git command that lists files, and has to list all of them. git ends
// such a command with 0 and a warning when it could not open a folder or read a file of
// ignore rules: what it then lists is not all there is. So a word on its standard error
// is an Error here, like a failure. `input` is what the command reads; `accepted` are the
// statuses that are no failure of this command, 0 when nothing else is said.
let whole = (cwd, args, ~environment: environment, ~input=?, ~accepted=[0]) => {
  let ran = run(cwd, args, ~environment, ~input?)
  switch ran.status {
  | Some(status) if accepted->Array.includes(status) =>
    ran.stderr->String.trim == ""
      ? Ok(ran.stdout)
      : Error(`git ${args->command} could not list everything: ${ran.stderr->firstLine}`)
  | _ => args->failed(ran)
  }
}

%%private(
  // What git cat-file --batch wrote, answer by answer. Of an object: a line with its
  // name, its type and its size, then that many bytes, then a line end. Of a name that
  // names no object, or one that is missing: a line that ends with "missing". None when
  // what git wrote is not that.
  let rec answers = (bytes, offset, found) =>
    if offset >= bytes->NodeJs.Buffer.length {
      Some(found)
    } else {
      switch bytes->NodeJs.Buffer.indexOfStringFrom("\n", ~offset) {
      | -1 => None
      | lineEnd =>
        let line =
          bytes->NodeJs.Buffer.subarray(~start=offset, ~end_=lineEnd)->NodeJs.Buffer.toString
        if line->String.endsWith(" missing") {
          bytes->answers(lineEnd + 1, found->Array.concat([None]))
        } else {
          switch line->String.split(" ") {
          | [_, kind, size] =>
            switch size->Int.fromString {
            | Some(size) =>
              let file = bytes->NodeJs.Buffer.subarray(~start=lineEnd + 1, ~end_=lineEnd + 1 + size)
              bytes->answers(
                lineEnd + 1 + size + 1,
                // A folder or a commit at that name is no file.
                found->Array.concat([kind == "blob" ? Some(file) : None]),
              )
            | None => None
            }
          | _ => None
          }
        }
      }
    }
)

// The files git has at these names, in their order, each as the bytes it is: ":0:<path>"
// for the staged version of a path, "HEAD:<path>" for the one of the last commit. All of
// them are asked of one git (cat-file --batch), which gives each as it is stored: no
// filter of the repository is run on it. None for a name at which git has no file, or
// whose object is missing. An Error when git failed, or did not answer every name: a name
// with a line end in it is read as two.
let blobBytes = (cwd, names, ~environment: environment) =>
  if names == [] {
    Ok([])
  } else {
    let args = ["cat-file", "--batch"]
    let ran = run(
      cwd,
      args,
      ~environment,
      ~input=names->Array.map(name => `${name}\n`)->Array.join(""),
    )
    switch (ran.status, ran.bytes->answers(0, [])) {
    | (Some(0), Some(found)) if found->Array.length == names->Array.length => Ok(found)
    | (Some(0), _) => Error("git cat-file did not answer for every file it was asked for")
    | _ => args->failed(ran)
    }
  }

// The same as texts.
let blobs = (cwd, names, ~environment: environment) =>
  blobBytes(cwd, names, ~environment)->Result.map(files =>
    files->Array.map(file => file->Option.map(bytes => bytes->NodeJs.Buffer.toString))
  )

%%private(
  let objectName = /^[0-9a-f]{40,64}$/

  // Whether a line of git cat-file --batch-check says that there is a file: the name of
  // the object, "blob" and a size. Of a name at which git has nothing the line ends with
  // "missing", and begins with the name that was asked for, which can be anything.
  let isFile = line =>
    !(line->String.endsWith(" missing")) &&
    switch line->String.split(" ") {
    | [object, "blob", size] => objectName->RegExp.test(object) && size->Int.fromString != None
    | _ => false
    }
)

// Whether git has a file at each of these names, in their order: "<commit>:<path>" for a
// path in the tree of a commit. All of them are asked of one git (cat-file
// --batch-check). False for a name at which git has no file: nothing, a folder, a
// submodule, what is inside a submodule. An Error when git failed, or did not answer
// once for every name: git reads a name to the end of its line, so a name with a line end
// in it is two names to git, and every answer after it would be taken for another name's.
let files = (cwd, names, ~environment: environment) =>
  if names == [] {
    Ok([])
  } else {
    let args = ["cat-file", "--batch-check"]
    let ran = run(
      cwd,
      args,
      ~environment,
      ~input=names->Array.map(name => `${name}\n`)->Array.join(""),
    )
    // The last answer ends with a line end too.
    let lines = ran.stdout->String.split("\n")->Array.slice(~start=0, ~end=-1)
    switch ran.status {
    | Some(0) if lines->Array.length == names->Array.length => Ok(lines->Array.map(isFile))
    | Some(0) => Error("git cat-file did not answer for every name it was asked for")
    | _ => args->failed(ran)
    }
  }

// The paths of the index whose file in the working tree is not as the index has it: it
// is not there, or it is another file than the one the index took down (another size,
// another time, another place on the disk), whatever is in it. git is asked without
// reading the files (diff-files), and by where a file is on the disk whatever the
// configuration says of that (core.checkStat), and without asking a program that watches
// the folder (core.fsmonitor). A file git could not look at it leaves out with a word on
// its standard error, and ends with 0: a word there is an Error, as for a list that is
// not whole.
let changedInTree = (cwd, ~environment: environment) => {
  let args = ["diff-files", "--name-only", "-z"]
  let ran = run(
    cwd,
    ["-c", "core.checkStat=default", "-c", "core.fsmonitor=false"]->Array.concat(args),
    ~environment,
  )
  switch ran.status {
  | Some(0) if ran.stderr->String.trim == "" => Ok(ran.stdout->String.split("\u0000"))
  | Some(0) => Error(`git ${args->command} could not look at every file: ${ran.stderr->firstLine}`)
  | _ => args->failed(ran)
  }
}

// The paths among these that git stores through a filter (the attribute `filter`, as a
// tool has it that keeps a file encrypted in the repository): what git has of such a file
// is not what is on disk.
let filtered = (cwd, paths, ~environment: environment) =>
  if paths == [] {
    Ok([])
  } else {
    whole(
      cwd,
      ["check-attr", "-z", "--stdin", "filter"],
      ~environment,
      ~input=paths->Array.map(path => `${path}\u0000`)->Array.join(""),
    )->Result.map(answered => {
      // A path, the name of the attribute and what it is set to, each ended by a NUL.
      let fields = answered->String.split("\u0000")
      paths->Array.filter(path =>
        fields->Array.someWithIndex(
          (field, index) =>
            field == path &&
            fields->Array.get(index + 1) == Some("filter") &&
            !(
              ["unspecified", "unset", "set", ""]->Array.includes(
                fields->Array.get(index + 2)->Option.getOr(""),
              )
            ),
        )
      )
    })
  }

// Feeds the output of a git command to the search, all of it, as it arrives. `input`:
// what the command is given to read, when it reads something.
let feed = (
  cwd,
  args,
  search: CheckSecrets_Searcher.t,
  ~input: option<NodeJs.Buffer.t>=?,
  ~environment: environment,
) =>
  Promise.make((resolve, _) => {
    let child = NodeJsGaps.ChildProcess.spawn(
      "git",
      pinned->Array.concat(args),
      {
        cwd,
        stdio: [input->Option.isSome ? "pipe" : "ignore", "pipe", "pipe"],
        env: environment->given,
      },
    )
    switch (input, child->NodeJs.ChildProcess.stdin) {
    | (Some(input), Some(stream)) =>
      // A git that ends before it has read all of it fails, and says why below: that it
      // reads no more is no second failure.
      stream->NodeJs.Stream.onError(_ => ())->ignore
      stream->NodeJs.Stream.write(input)->ignore
      stream->NodeJs.Stream.end_
    | _ => ()
    }
    let stderr = ref("")
    child
    ->NodeJs.ChildProcess.stdout
    ->Option.forEach(stream =>
      stream->NodeJs.Stream.Readable.onData(piece => search.feed(piece))->ignore
    )
    child
    ->NodeJs.ChildProcess.stderr
    ->Option.forEach(stream =>
      stream
      ->NodeJs.Stream.Readable.onData(
        piece => stderr := stderr.contents ++ piece->NodeJs.Buffer.toString,
      )
      ->ignore
    )
    child
    ->NodeJs.ChildProcess.onError(error =>
      resolve(
        Error(`git ${args->command} did not start: ${error->JsExn.message->Option.getOr("")}`),
      )
    )
    ->ignore
    child
    ->NodeJs.ChildProcess.onClose(status =>
      // The status is null when a signal ended git, where the binding's type says int.
      if status->Nullable.make->Nullable.toOption != Some(0) {
        resolve(Error(`git ${args->command} failed: ${stderr.contents->reasonIn}`))
      } else {
        search.cut()
        resolve(Ok())
      }
    )
    ->ignore
  })
