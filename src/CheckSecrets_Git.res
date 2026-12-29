// The git commands of check-secrets. A git that fails is no answer: each gives an Error
// with the reason, which the tool reports as "could not look", never as "no".
//
// Each takes the environment git runs with. None: that of the check's own process, which
// is how the command runs it. Some: these variables and no other, which is how a test
// keeps the configuration, the language and the GIT_DIR of the machine out of git. It
// has no default, so that no caller leaves it out without saying so.
type environment = option<dict<string>>

// The variables of an environment: those given, or those of the check's own process.
let variables = (environment: environment) =>
  environment->Option.getOr(NodeJsGaps.Process.process->NodeJs.Process.env)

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

  // The first line of what git wrote about a failure.
  let firstLine = text => text->String.trim->String.split("\n")->Array.get(0)->Option.getOr("")
)

// How a git command ended: its status, None when it did not start or a signal ended it,
// and what it wrote: as text, and the standard output as the bytes it is too.
type ran = {status: option<int>, stdout: string, stderr: string, bytes: NodeJs.Buffer.t}

%%private(
  let run = (cwd, args, ~environment: environment, ~input=?) => {
    let result = NodeJsGaps.ChildProcess.spawnSync(
      "git",
      args,
      {
        cwd,
        maxBuffer: 1 << 30,
        env: ?environment,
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
    `git ${args->command} failed${stderr == "" ? "" : `: ${stderr->firstLine}`}`,
  )
)

// The output of a git command that must succeed.
let output = (cwd, args, ~environment: environment) => {
  let ran = run(cwd, args, ~environment)
  ran.status == Some(0) ? Ok(ran.stdout) : args->failed(ran)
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
              let text =
                bytes
                ->NodeJs.Buffer.subarray(~start=lineEnd + 1, ~end_=lineEnd + 1 + size)
                ->NodeJs.Buffer.toString
              bytes->answers(
                lineEnd + 1 + size + 1,
                // A folder or a commit at that name is no file.
                found->Array.concat([kind == "blob" ? Some(text) : None]),
              )
            | None => None
            }
          | _ => None
          }
        }
      }
    }
)

// The texts of the files git has at these names, in their order: ":0:<path>" for the
// staged version of a path, "HEAD:<path>" for the one of the last commit. All of them are
// asked of one git (cat-file --batch), which gives each as it is stored: no filter of the
// repository is run on it. None for a name at which git has no file, or whose object is
// missing. An Error when git failed, or did not answer every name: a name with a line end
// in it is read as two.
let blobs = (cwd, names, ~environment: environment) =>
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
// every name: a name with a line end in it is read as two, and no such name is asked.
let files = (cwd, names, ~environment: environment) =>
  if names == [] {
    Ok([])
  } else if names->Array.some(name => name->String.includes("\n")) {
    Error("a name with a line end in it is not asked of git")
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

// Feeds the output of a git command to the search, all of it, as it arrives.
let feed = (cwd, args, search: CheckSecrets_Searcher.t, ~environment: environment) =>
  Promise.make((resolve, _) => {
    let child = NodeJsGaps.ChildProcess.spawn(
      "git",
      args,
      {cwd, stdio: ["ignore", "pipe", "pipe"], env: ?environment},
    )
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
        resolve(Error(`git ${args->command} failed: ${stderr.contents->firstLine}`))
      } else {
        search.cut()
        resolve(Ok())
      }
    )
    ->ignore
  })
