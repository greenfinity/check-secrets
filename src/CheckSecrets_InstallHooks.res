// check-secrets install-hooks: writes the block of check-secrets into the pre-commit and
// the pre-push hook of a project, or says whether it is there.
//
//   check-secrets install-hooks                       writes the two hook files
//   check-secrets install-hooks --check               changes nothing: are the blocks those of
//                                                     this version? For a project's CI
//   check-secrets install-hooks --hooks-dir <folder>  the folder of the hooks, where
//                                                     core.hooksPath does not say it (a fresh
//                                                     clone, CI); with --check as well
//
// It is run in the folder of the project's package.json, the one whose node_modules has
// the package: the block looks for the command there, in each worktree.
//
// The folder of the hooks is the one core.hooksPath names. When it is not set, nothing
// is written: git's own folder, .git/hooks, is not committed, and a hook there would
// protect this one clone. --hooks-dir names a folder whatever the setting says.
//
// What it does to a file is the rule of CheckSecrets_HookFiles: no file, and it makes one,
// the frame with the block; the block is there, in a file of the frame, and what is
// between the two marker lines is written again, and nothing else; the frame is there
// without the block, and the block goes before its last line; any other file is left as
// it is, and the block is printed with where it goes. One line says which, for each file.
// What a file of the frame is, is read from its text, and said there: a file in which
// the hook may not come to the block, or may lose its status after it, is none, for the
// installer and for --check alike.
//
// The project's values it fills in are read from the project: the folder, from where it
// was run; what a person runs for the project's node, `nvm use` where an .nvmrc is; what
// a person runs for its packages, from the lock file that is there. Each is looked for
// in the folder it was run in and in those above it, up to the top of the repository.
// They are words of the hook's messages and decide nothing.
//
// It does not commit, does not set core.hooksPath, and does not touch a project's CI. A
// second run changes nothing. What it does not write, it does not change: a file is
// handled as its bytes, and a new one takes the place of the old one whole, or not at
// all.

// What was asked for.
type asked = {check: bool, hooksDir: option<string>}

let usage = "       check-secrets install-hooks [--check] [--hooks-dir <folder>]"

%%private(
  let rec parsed = (arguments, asked) =>
    switch arguments {
    | list{} => Some(asked)
    | list{"--check", ...rest} if !asked.check => rest->parsed({...asked, check: true})
    | list{"--hooks-dir", folder, ...rest} if asked.hooksDir == None && folder != "" =>
      rest->parsed({...asked, hooksDir: Some(folder)})
    | _ => None
    }
)

// None for anything else: an option it does not know, one given twice, a folder that is
// missing or empty.
let parse = arguments => arguments->List.fromArray->parsed({check: false, hooksDir: None})

// How it ended. The command exits with 0, 1 and 2 for the first three, and with 2 and
// the usage for the last.
type outcome =
  // Both hook files have the block of this version.
  | InPlace
  // One of them has not: it is to be pasted by hand, or --check found it otherwise.
  | NotInPlace
  // Nothing was done: why.
  | CouldNot(string)
  | Usage

// The lock files of the package managers, and what a person runs to install by each.
let installers = [
  ("yarn.lock", "yarn install"),
  ("pnpm-lock.yaml", "pnpm install"),
  ("package-lock.json", "npm install"),
  ("npm-shrinkwrap.json", "npm install"),
  ("bun.lock", "bun install"),
  ("bun.lockb", "bun install"),
]

%%private(
  let exists = path => path->NodeJs.Fs.existsSync

  // The folder of the project and those above it, up to the top of the repository.
  let upFrom = (top, folder) => {
    let names = folder->String.split("/")->Array.filter(name => name != "")
    Array.fromInitializer(~length=names->Array.length + 1, index =>
      [top]
      ->Array.concat(names->Array.slice(~start=0, ~end=names->Array.length - index))
      ->Array.join("/")
    )
  }
)

// The project's values, read from the project: `folder` is the path of its package.json's
// folder from the top of the repository, "" for the top itself.
let projectIn = (top, folder): CheckSecrets_HookFiles.project => {
  let folders = top->upFrom(folder)
  {
    folder,
    node: folders->Array.some(folder => `${folder}/.nvmrc`->exists) ? "nvm use" : "",
    install: folders
    ->Array.findMap(folder =>
      installers->Array.findMap(((lock, command)) =>
        `${folder}/${lock}`->exists ? Some(command) : None
      )
    )
    ->Option.getOr("npm install"),
  }
}

// Whether bash reads a text as whole commands: it is asked to read it and to run none of
// it (bash -n), in an environment without the file bash reads before a script. False as
// well when bash could not be asked. The text is one of bytes, a character for each
// (`bytesOf`).
let parses = (~cwd, ~environment) =>
  text => {
    let result = NodeJsGaps.ChildProcess.spawnSync(
      "bash",
      ["-n"],
      {
        cwd,
        maxBuffer: 1 << 20,
        env: ?(environment->CheckSecrets_Git.without(["BASH_ENV", "ENV"])),
        input: text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.latin1),
      },
    )
    result.error->Nullable.toOption->Option.isNone && result.status->Nullable.toOption == Some(0)
  }

%%private(
  // A hook file is the project's, and not all of it need be text in UTF-8: a comment in
  // another encoding, a byte of anything. So a file is handled as its bytes, a character
  // for each, and written back as those: what is not the block comes out byte for byte
  // as it went in. What the installer writes itself, the block with the project's values,
  // is turned into the bytes of its UTF-8 first.
  let bytesOf = text =>
    text->NodeJs.Buffer.fromString->NodeJs.Buffer.toStringWithEncoding(NodeJs.StringEncoding.latin1)

  let inBytes = (
    {folder, node, install}: CheckSecrets_HookFiles.project,
  ): CheckSecrets_HookFiles.project => {
    folder: folder->bytesOf,
    node: node->bytesOf,
    install: install->bytesOf,
  }

  // A path with every link on the way to it followed, as far as the path is there: what
  // is below the last folder that is there stays as it is written.
  let rec real = path =>
    switch path->NodeJsGaps.Fs.realpathSync {
    | real => real
    | exception JsExn(_) =>
      let above = path->NodeJs.Path.dirname
      above == path ? path : NodeJs.Path.join2(above->real, path->NodeJs.Path.basename)
    }

  // A path from the top of the repository, None when it is not below it.
  let below = (path, ~top) => {
    let fromTop = NodeJs.Path.relative(~from=top, ~to_=path)
    fromTop->String.startsWith("..") || fromTop->NodeJs.Path.isAbsolute ? None : Some(fromTop)
  }

  // A path as the lines name it: from the top of the repository, when it is in it.
  let named = (path, ~top) =>
    switch path->below(~top) {
    | Some("") | None => path
    | Some(fromTop) => fromTop
    }

  // Whether a path is in the repository's working tree, and not in what git keeps of the
  // repository there.
  let inTheTree = (path, ~top) =>
    switch path->below(~top) {
    | Some("") | None => false
    | Some(fromTop) => !(fromTop == ".git" || fromTop->String.startsWith(".git/"))
    }

  // The folder core.hooksPath names, None when it is not set. git reads a path that is
  // not absolute from the top of the worktree, where it runs a hook. Links on the way
  // to it are followed, as they are for the top git names: a folder of the repository
  // that the setting reaches through a link is still that folder.
  let configured = (~top, ~environment) =>
    CheckSecrets_Git.pathSetting(top, "core.hooksPath", ~environment)->Result.map(path =>
      path->Option.flatMap(path => path == "" ? None : Some(NodeJs.Path.resolve([top, path])->real))
    )

  let withHooksDir = "Name the project's folder of hooks with --hooks-dir <folder>, which is taken as it is named."

  // The folder of the hooks: the one that was named, or the one of core.hooksPath, when
  // the files of that one can be committed with the project.
  let hooksFolder = (~top, ~project, ~hooksDir, ~configured, ~environment) =>
    switch (hooksDir, configured) {
    | (Some(folder), _) => Ok(NodeJs.Path.resolve([project, folder])->real)
    | (None, None) =>
      Error(
        "core.hooksPath is not set in this repository, so there is no folder of hooks to write to. git's own, .git/hooks, is not committed: a hook there would protect this one clone. Set it to a folder of the repository (`git config core.hooksPath .githooks`) and run this again, or name the folder with --hooks-dir <folder>.",
      )
    | (None, Some(folder)) if !(folder->inTheTree(~top)) =>
      Error(
        `core.hooksPath names ${folder}, which is not a folder of this repository's files: a hook there is not committed with the project. ${withHooksDir}`,
      )
    | (None, Some(folder)) =>
      // The question is put for the two files themselves. One that is committed already
      // is none git ignores, whatever the rules say.
      switch CheckSecrets_HookFiles.hooks
      ->Array.map(hook =>
        CheckSecrets_Git.ignores(
          top,
          `${folder}/${hook->CheckSecrets_HookFiles.name}`,
          ~environment,
        )
      )
      ->Array.reduce(Ok(false), (ignored, one) =>
        switch (ignored, one) {
        | (Error(reason), _) | (Ok(_), Error(reason)) => Error(reason)
        | (Ok(ignored), Ok(one)) => Ok(ignored || one)
        }
      ) {
      | Error(reason) => Error(reason)
      | Ok(true) =>
        Error(
          `core.hooksPath names ${folder->named(
              ~top,
            )}, which git ignores in this repository (a rule of a .gitignore names it): a hook there is not committed with the project, and would protect this one clone. That is the folder of a tool that manages hooks, when one is used. ${withHooksDir}`,
        )
      | Ok(false) => Ok(folder)
      }
    }

  // The bytes of a file, a character for each; None when there is none.
  let read = path =>
    try {
      Ok(
        Some(
          path
          ->NodeJs.Fs.readFileSync
          ->NodeJs.Buffer.toStringWithEncoding(NodeJs.StringEncoding.latin1),
        ),
      )
    } catch {
    | JsExn(error) =>
      switch error->NodeJsGaps.Error.code {
      | Some("ENOENT") => Ok(None)
      | code => Error(`it could not be read (${code->Option.getOr("no code")})`)
      }
    }

  // The mode of a file, None when there is none.
  let modeOf = path =>
    try {
      Some((path->NodeJsGaps.Fs.statSync).mode->Int.bitwiseAnd(0o777))
    } catch {
    | JsExn(_) => None
    }

  // Whether git would run the file: a hook that is not executable is passed over.
  let executable = path =>
    path->modeOf->Option.mapOr(false, mode => mode->Int.bitwiseAnd(0o111) != 0)

  // A mode with which whoever can read the file can run it.
  let runnable = mode => mode->Int.bitwiseOr(mode->Int.bitwiseAnd(0o444)->Int.shiftRight(2))

  let code = error => error->NodeJsGaps.Error.code->Option.getOr("no code")

  // Writes the file, one git can run, with the folders on the way to it. The bytes go
  // into a file beside it first, which then takes its name: a write that stops halfway
  // (a full disk, a limit, a signal) leaves the hook that was there as it was, whole, and
  // never a part of the new one in its place. A link is followed: the file it leads to is
  // the one replaced.
  let write = (path, text) => {
    let target = path->real
    let folder = target->NodeJs.Path.dirname
    let beside = `${folder}/.${target->NodeJs.Path.basename}.check-secrets-${NodeJsGaps.Process.process
      ->NodeJs.Process.pid
      ->Int.toString}.tmp`
    let mode = target->modeOf->Option.mapOr(0o755, runnable)
    try {
      folder->NodeJs.Fs.mkdirSyncWith({recursive: true})
      beside->NodeJs.Fs.writeFileSyncWith(
        text->NodeJs.Buffer.fromStringWithEncoding(NodeJs.StringEncoding.latin1),
        {mode: mode},
      )
      // The mode as it is meant, whatever the mask of the process took from it.
      beside->NodeJsGaps.Fs.chmodSync(mode)
      NodeJs.Fs.renameSync(~from=beside, ~to_=target)
      Ok()
    } catch {
    | JsExn(error) =>
      try {
        beside->NodeJs.Fs.unlinkSync
      } catch {
      | JsExn(_) => ()
      }
      Error(`it could not be written (${error->code}); what was there is as it was`)
    }
  }

  // Makes a file one git can run, and changes nothing else of it.
  let makeRunnable = path =>
    try {
      path->NodeJsGaps.Fs.chmodSync(path->modeOf->Option.mapOr(0o755, runnable))
      Ok()
    } catch {
    | JsExn(error) => Error(`it could not be made executable (${error->code})`)
    }

  let shown = (hook, project) =>
    `A file of the shape the block is put into, with the block:\n\n${CheckSecrets_HookFiles.whole(
        hook,
        project,
      )}`

  // What is printed for a file whose block is to be pasted by hand.
  let byHand = (reason, hook, project) =>
    `to be pasted by hand: ${reason}. Where the block goes in such a file is not guessed at. It belongs at the top level of the file (in no function, and before anything that ends the hook: an \`exec\`, an \`exit\`), where \`status\` is what the hook exits with${switch hook {
      | CheckSecrets_HookFiles.PreCommit => ""
      | PrePush => ", below the block that reads the lines git gives for the refs of the push; that one is the first step of the hook, right below `status=0`, since a standard input can be read once"
      }}. ${shown(hook, project)}`

  // What is said of a file that has the block where the hook may not reach it.
  let notReached = reason =>
    `the block is there, and the text of the file does not tell that the hook reaches it and exits with its status: ${reason}`

  // One hook file written: whether the block is in place then, and the line that says
  // what was done.
  let install = (path, hook, project, ~parses) =>
    switch path->read {
    | Error(reason) => Error(reason)
    | Ok(file) =>
      let written = (text, done) => path->write(text)->Result.map(() => (true, done))
      switch file->CheckSecrets_HookFiles.place(hook, project->inBytes, ~parses) {
      | Created(text) => text->written("created")
      | Added(text) =>
        text->written(
          switch hook {
          | PreCommit => "updated: the block is put before the last line"
          | PrePush => "updated: the block is put before the last line, and the one that reads the lines of the push right below `status=0`"
          },
        )
      | Replaced(text) => text->written("updated: the block is written again")
      | Unchanged if path->executable => Ok((true, "unchanged"))
      | Unchanged =>
        path
        ->makeRunnable
        ->Result.map(() => (true, "updated: the file is made executable, for git to run it"))
      | ByHand(reason) => Ok((false, reason->byHand(hook, project)))
      | Unsound(reason) =>
        Ok((
          false,
          `${reason->notReached}. The file is left as it is, to be put right by hand. ${shown(
              hook,
              project,
            )}`,
        ))
      }
    }

  // One hook file looked at, and nothing changed.
  let check = (path, hook, project, ~parses) =>
    switch path->read {
    | Error(reason) => Error(reason)
    | Ok(None) => Ok((false, "there is no such file: run `check-secrets install-hooks`"))
    | Ok(Some(file)) =>
      switch file->CheckSecrets_HookFiles.matches(hook, project->inBytes, ~parses) {
      | Matches if path->executable => Ok((true, "the block is the one of this version"))
      | Matches =>
        Ok((
          false,
          "the block is the one of this version, but the file is not executable, and git runs no such hook: run `check-secrets install-hooks`",
        ))
      | Differs =>
        Ok((
          false,
          "the block is not the one this version writes for this project: run `check-secrets install-hooks`",
        ))
      | NotReached(reason) => Ok((false, reason->notReached))
      | NoBlock =>
        Ok((false, "it has no block of check-secrets: run `check-secrets install-hooks`"))
      }
    }
)

// The command of the hooks as a package manager links it into the project.
let command = "node_modules/.bin/check-secrets-hook"

// Does what was asked in the project of this working directory, with git run in this
// environment (CheckSecrets_Git: None is that of the process), and gives how it ended
// with the lines to print: one for each hook file, and after them what else there is to
// say.
//
// Where the repository and the top of its working tree are is told as the check tells it
// (CheckSecrets_Worktrees.top): run by a git hook, in a folder below the top, git would
// name that folder as the top; and where the check says that it cannot tell (a folder
// in the working tree of another repository than the environment names, for one), the
// installer writes nothing. The folder of the project is where this one is from that
// top. Every git command after that is run as the check runs its own: in the top
// folder, in the environment that names the repository, its working tree and its index
// by absolute paths.
let run = (~cwd, ~arguments, ~environment) =>
  switch arguments->parse {
  | None => (Usage, [])
  | Some({check: checking, hooksDir}) =>
    let located =
      cwd
      ->CheckSecrets_Worktrees.top(~environment)
      ->Result.flatMap(((top, told)) => {
        let top = top->real
        switch cwd->real->below(~top) {
        | None => Error(`git names ${top} as the top of the worktree, and this folder is not in it`)
        | Some(folder) =>
          configured(~top, ~environment=told)->Result.map(configured => (
            top,
            told,
            folder->String.split(NodeJs.Path.sep)->Array.join("/"),
            configured,
          ))
        }
      })
    switch located {
    | Error(reason) => (
        CouldNot(
          `where the repository and the top of its working tree are could not be told from this folder (${reason})`,
        ),
        [],
      )
    | Ok((top, told, folder, configured)) =>
      let project = folder == "" ? top : `${top}/${folder}`
      let values = top->projectIn(folder)
      let parses = parses(~cwd=top, ~environment)
      switch hooksFolder(~top, ~project, ~hooksDir, ~configured, ~environment=told) {
      | Error(reason) => (CouldNot(reason), [])
      | Ok(_) if !checking && !(`${project}/${command}`->exists) => (
          CouldNot(
            `there is no ${command} in ${project}. This is run in the folder of the package.json that has @greenfinity/check-secrets among its dependencies, after the packages are installed: the block looks for the command there.`,
          ),
          [],
        )
      | Ok(hooks) =>
        let results = CheckSecrets_HookFiles.hooks->Array.map(hook => {
          let path = `${hooks}/${hook->CheckSecrets_HookFiles.name}`
          let name = path->named(~top)
          switch checking
            ? path->check(hook, values, ~parses)
            : path->install(hook, values, ~parses) {
          | Ok((inPlace, line)) => Ok((inPlace, `${name}: ${line}`))
          | Error(reason) => Error(`${name}: ${reason}`)
          }
        })
        let lines = results->Array.filterMap(result =>
          switch result {
          | Ok((_, line)) => Some(line)
          | Error(_) => None
          }
        )
        // git runs the hooks of the folder core.hooksPath names, and of no other.
        let notes =
          !checking && configured != Some(hooks)
            ? [
                `core.hooksPath is ${configured->Option.mapOr("not set", folder =>
                    `set to ${folder->named(~top)}`
                  )} in this clone: git runs these hooks once it names their folder (\`git config core.hooksPath ${hooks->named(
                    ~top,
                  )}\`). The setting is each clone's own, and this command does not change it.`,
              ]
            : []
        switch results->Array.findMap(result =>
          switch result {
          | Error(reason) => Some(reason)
          | Ok(_) => None
          }
        ) {
        | Some(reason) => (CouldNot(reason), lines)
        | None => (
            results->Array.every(result =>
              switch result {
              | Ok((inPlace, _)) => inPlace
              | Error(_) => false
              }
            )
              ? InPlace
              : NotInPlace,
            lines->Array.concat(notes),
          )
        }
      }
    }
  }

// The line that says why nothing was done.
let said = reason => `check-secrets install-hooks: ${reason}`
