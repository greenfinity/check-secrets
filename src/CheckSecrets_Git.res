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
// and what it wrote.
type ran = {status: option<int>, stdout: string, stderr: string}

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
