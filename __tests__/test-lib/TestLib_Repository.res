// What the tests of the command share: small git repositories made in the system's
// temporary folder, with made-up values planted in made-up env files, and the command run
// in them. git gets an environment of the test's own, and nothing of the user's git
// configuration. A test file that makes a repository takes the folders away after its
// cases: afterAll(TestLib_Repository.cleanUp).

// The repository root.
let root = NodeJs.Process.process->NodeJs.Process.cwd

// The command, as a person runs it.
let script = `${root}/bin/check-secrets.mjs`

// The command for git hooks, which the hook files of a project run.
let hookScript = `${root}/bin/check-secrets-hook`

let secret = "made-up-secret-0123456789"

let environment = home =>
  Dict.fromArray([
    ("PATH", NodeJs.Process.process->NodeJs.Process.env->Dict.get("PATH")->Option.getOr("")),
    ("HOME", home),
    ("GIT_CONFIG_GLOBAL", "/dev/null"),
    ("GIT_CONFIG_NOSYSTEM", "1"),
  ])

let folders = []

// Takes away every folder made here.
let cleanUp = () =>
  folders->Array.forEach(folder =>
    folder->TestLib_NodeJsGaps.Fs.rmSync({recursive: true, force: true})
  )

let folder = () => {
  let folder = `${NodeJs.Os.tmpdir()}/check-secrets-`->TestLib_NodeJsGaps.Fs.mkdtempSync
  folders->Array.push(folder)
  folder
}

type ran = {status: option<int>, stdout: string, stderr: string}

// A command run to its end in a repository, with the test's environment. The output comes
// as buffers. The status is None when the command did not start or a signal ended it:
// Node gives null then, where the binding's type says int.
let run = (repository, command, args) => {
  let result = NodeJs.ChildProcess.spawnSync(
    command,
    args,
    {cwd: repository, env: environment(repository)},
  )
  {
    status: result.status->Nullable.make->Nullable.toOption,
    stdout: result.stdout->NodeJs.Buffer.toString,
    stderr: result.stderr->NodeJs.Buffer.toString,
  }
}

// The output of a git command that must succeed, trimmed.
let gitOutput = (repository, args) => {
  let result = repository->run("git", args)
  if result.status != Some(0) {
    JsError.throwWithMessage(`git ${args->Array.join(" ")}: ${result.stderr}`)
  }
  result.stdout->String.trim
}

// The name and the address of the tests' commits. A git command that needs them and gets
// none makes them up from the system's user and host name, which it can on one system and
// cannot on another, where it ends before it does anything.
let identity = ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"]

let git = (repository, args) => repository->gitOutput(identity->Array.concat(args))->ignore

// A git command that must stop with this status, as a merge does at a conflict, with 1:
// ending with another one, it has not made what the test is about.
let gitStopping = (repository, args, ~status) => {
  let result = repository->run("git", identity->Array.concat(args))
  if result.status != Some(status) {
    let command = args->Array.join(" ")
    let said = result.stdout ++ result.stderr
    JsError.throwWithMessage(`git ${command} did not stop with ${status->Int.toString}: ${said}`)
  }
}

// A file of the repository, in whatever folder of it: the folders on the way are made.
let write = (repository, name, text) => {
  let path = `${repository}/${name}`
  path->NodeJs.Path.dirname->NodeJs.Fs.mkdirSyncWith({recursive: true})
  path->NodeJs.Fs.writeFileSync(text->NodeJs.Buffer.fromString)
}

// A repository with one commit (a README) and the env files of these names and texts,
// which git ignores but for .env.example, as here.
let repositoryWith = envFiles => {
  let repository = folder()
  repository->git(["init", "-q", "-b", "main"])
  repository->write(".gitignore", ".env\n.env.*\n!.env.example\n")
  repository->write("README.md", "# a test\n")
  repository->git(["add", "-A"])
  repository->git(["commit", "-q", "-m", "first"])
  envFiles->Array.forEach(((name, text)) => repository->write(name, text))
  repository
}

// The same with a .env.local of this text, or with no env file.
let repositoryOf = envFile =>
  repositoryWith(envFile->Option.mapOr([], text => [(".env.local", text)]))

let repository = () => repositoryOf(Some(`KEY=${secret}\n`))

let stage = (repository, name, text) => {
  repository->write(name, text)
  repository->git(["add", name])
}

let commit = (repository, name, text) => {
  repository->stage(name, text)
  repository->git(["commit", "-q", "-m", `add ${name}`])
}

type outcome = {status: option<int>, answer: string, output: string}

// The exit status of a command like check-secrets and the first word of what it printed.
let checkWith = (repository, script, args) => {
  let result = repository->run(script, args)
  {
    status: result.status,
    answer: result.stdout->String.split(":")->Array.get(0)->Option.getOr(""),
    output: result.stdout ++ result.stderr,
  }
}

// The same of the command of this repository.
let check = (repository, args) => repository->checkWith(script, args)

let answer = (repository, args) => {
  let {status, answer} = repository->check(args)
  (status, answer)
}

// The top of a worktree as git names it: the temporary folder is behind a link on macOS.
let top = repository => repository->gitOutput(["rev-parse", "--show-toplevel"])

// The command of this repository run with more in its environment than the tests give it
// otherwise: the options of node, for one.
let checkIn = (repository, args, ~more) => {
  let result = NodeJs.ChildProcess.spawnSync(
    script,
    args,
    {
      cwd: repository,
      env: Dict.fromArray(environment(repository)->Dict.toArray->Array.concat(more)),
    },
  )
  {
    status: result.status->Nullable.make->Nullable.toOption,
    stdout: result.stdout->NodeJs.Buffer.toString,
    stderr: result.stderr->NodeJs.Buffer.toString,
  }
}

// A git command that makes a commit, with this date as the commit's own: the order git
// lists commits in goes by their dates.
let gitAt = (repository, date, args) => {
  let result = NodeJs.ChildProcess.spawnSync(
    "git",
    ["-c", "user.name=Test", "-c", "user.email=test@example.invalid"]->Array.concat(args),
    {
      cwd: repository,
      env: Dict.fromArray(
        environment(repository)
        ->Dict.toArray
        ->Array.concat([("GIT_AUTHOR_DATE", date), ("GIT_COMMITTER_DATE", date)]),
      ),
    },
  )
  if result.status->Nullable.make->Nullable.toOption != Some(0) {
    JsError.throwWithMessage(
      `git ${args->Array.join(" ")}: ${result.stderr->NodeJs.Buffer.toString}`,
    )
  }
}

// The short name git gives a commit, as the lines below a "yes" have it.
let short = (repository, commit) => repository->gitOutput(["rev-parse", "--short", commit])

// A linked worktree of the repository, on a branch of its own, in a folder of its own.
let linked = repository => {
  let worktree = folder()
  repository->git([
    "worktree",
    "add",
    "-q",
    "-b",
    `side-${worktree->NodeJs.Path.basename}`,
    worktree,
  ])
  worktree
}

// The command as a hook starts it, a line of shell.
let hooked = `exec "${NodeJs.Process.process->NodeJs.Process.execPath}" "${script}"`

// Gives the repository a pre-commit hook of these shell lines. The hooks are the
// repository's: a commit in any of its worktrees runs them.
let hook = (repository, lines) => {
  let path = `${repository}/.git/hooks/pre-commit`
  repository->write(".git/hooks/pre-commit", `#!/bin/sh\n${lines}\n`)
  path->NodeJsGaps.Fs.chmodSync(0o755)
}

type committed = {status: option<int>, said: string, commits: string}

// A commit tried in a worktree, as a person makes one, hooks and all: how git ended, what
// it and the hook said, and how many commits the branch has after it.
let tryCommit = (worktree, args) => {
  let result =
    worktree->run(
      "git",
      [
        "-c",
        "user.name=Test",
        "-c",
        "user.email=test@example.invalid",
        "commit",
        "-m",
        "tried",
      ]->Array.concat(args),
    )
  {
    status: result.status,
    said: result.stdout ++ result.stderr,
    commits: worktree->gitOutput(["rev-list", "--count", "HEAD"]),
  }
}

// A link at this name of the repository that leads nowhere: an env file that is listed
// and cannot be read.
let dangling = (repository, name) =>
  TestLib_NodeJsGaps.Fs.symlinkSync(
    ~target=`${repository}/nothing-is-here`,
    ~path=`${repository}/${name}`,
  )

// The command run in a worktree while this text is served once on a named pipe at this
// path, as a tool does that keeps an .env as a pipe: what the command printed, trimmed,
// and how it ended. The writer waits for a reader; if the command never reads the pipe,
// the writer is ended after it.
let checkPiped = (worktree, ~pipe, ~text, args) => {
  let result = worktree->run(
    "sh",
    [
      "-c",
      `mkfifo "$1" || exit 99
printf '%s' "$2" > "$1" &
writer=$!
shift 2
"$@"
status=$?
kill "$writer" 2>/dev/null
exit "$status"`,
      "sh",
      pipe,
      text,
      NodeJs.Process.process->NodeJs.Process.execPath,
      script,
    ]->Array.concat(args),
  )
  (result.status, result.stdout->String.trim)
}

// The two commands of the package linked into the node_modules of a project, as a
// package manager links them: of the project whose package.json is in this folder of the
// repository, "" for its top.
let installIn = (repository, folder) => {
  let bin = `${repository}/${folder == "" ? "" : `${folder}/`}node_modules/.bin`
  bin->NodeJs.Fs.mkdirSyncWith({recursive: true})
  TestLib_NodeJsGaps.Fs.symlinkSync(~target=script, ~path=`${bin}/check-secrets`)
  TestLib_NodeJsGaps.Fs.symlinkSync(~target=hookScript, ~path=`${bin}/check-secrets-hook`)
}

// A new repository with no commit, whose hooks are those of its folder .githooks, with
// an env file that git ignores and the package installed at its top.
let emptyRepository = () => {
  let repository = folder()
  repository->git(["init", "-q", "-b", "main"])
  repository->git(["config", "core.hooksPath", ".githooks"])
  repository->write(".gitignore", ".env\nnode_modules\n")
  repository->write(".env", `KEY=${secret}\n`)
  repository->installIn("")
  repository
}

// The text of a file of the repository.
let textOf = (repository, name) =>
  `${repository}/${name}`->NodeJs.Fs.readFileSync->NodeJs.Buffer.toString

// Whether a file of the repository is one that can be run.
let runs = (repository, name) =>
  (`${repository}/${name}`->NodeJsGaps.Fs.statSync).mode->Int.bitwiseAnd(0o111) != 0
