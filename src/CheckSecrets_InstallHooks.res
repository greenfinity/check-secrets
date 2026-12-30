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
// the frame with the block; the block is there, and what is between the two marker lines
// is written again, and nothing else; the frame is there without the block, and the block
// goes before its last line; any other file is left as it is, and the block is printed
// with where it goes. One line says which, for each file.
//
// The project's values it fills in are read from the project: the folder, from where it
// was run; what a person runs for the project's node, `nvm use` where an .nvmrc is; what
// a person runs for its packages, from the lock file that is there. Each is looked for
// in the folder it was run in and in those above it, up to the top of the repository.
// They are words of the hook's messages and decide nothing.
//
// It does not commit, does not set core.hooksPath, and does not touch a project's CI. A
// second run changes nothing.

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

%%private(
  // A path as the lines name it: from the top of the repository, when it is in it.
  let named = (path, ~top) => {
    let fromTop = NodeJs.Path.relative(~from=top, ~to_=path)
    fromTop == "" || fromTop->String.startsWith("..") || fromTop->NodeJs.Path.isAbsolute
      ? path
      : fromTop
  }

  // Whether a path is in the repository's working tree, and not in what git keeps of the
  // repository there.
  let committable = (path, ~top) => {
    let fromTop = NodeJs.Path.relative(~from=top, ~to_=path)
    !(
      fromTop == "" ||
      fromTop->String.startsWith("..") ||
      fromTop->NodeJs.Path.isAbsolute ||
      fromTop == ".git" ||
      fromTop->String.startsWith(".git/")
    )
  }

  // The folder core.hooksPath names, None when it is not set. git reads a path that is
  // not absolute from the top of the worktree, where it runs a hook.
  let configured = (~top, ~environment) =>
    CheckSecrets_Git.pathSetting(top, "core.hooksPath", ~environment)->Result.map(path =>
      path->Option.flatMap(path => path == "" ? None : Some(NodeJs.Path.resolve([top, path])))
    )

  // The folder of the hooks: the one that was named, or the one of core.hooksPath.
  let hooksFolder = (~top, ~project, ~hooksDir, ~configured) =>
    switch (hooksDir, configured) {
    | (Some(folder), _) => Ok(NodeJs.Path.resolve([project, folder]))
    | (None, None) =>
      Error(
        "core.hooksPath is not set in this repository, so there is no folder of hooks to write to. git's own, .git/hooks, is not committed: a hook there would protect this one clone. Set it to a folder of the repository (`git config core.hooksPath .githooks`) and run this again, or name the folder with --hooks-dir <folder>.",
      )
    | (None, Some(folder)) =>
      folder->committable(~top)
        ? Ok(folder)
        : Error(
            `core.hooksPath names ${folder}, which is not a folder of this repository's files: a hook there is not committed with the project. Name the project's folder of hooks with --hooks-dir <folder>.`,
          )
    }

  // The text of a file, None when there is none.
  let read = path =>
    try {
      Ok(Some(path->NodeJs.Fs.readFileSync->NodeJs.Buffer.toString))
    } catch {
    | JsExn(error) =>
      switch error->NodeJsGaps.Error.code {
      | Some("ENOENT") => Ok(None)
      | code => Error(`it could not be read (${code->Option.getOr("no code")})`)
      }
    }

  // Whether git would run the file: a hook that is not executable is passed over.
  let executable = path =>
    try {
      (path->NodeJsGaps.Fs.statSync).mode->Int.bitwiseAnd(0o111) != 0
    } catch {
    | JsExn(_) => false
    }

  // Writes the file, with the folders on the way to it, and makes it one that git runs.
  let write = (path, text) =>
    try {
      path->NodeJs.Path.dirname->NodeJs.Fs.mkdirSyncWith({recursive: true})
      path->NodeJs.Fs.writeFileSync(text->NodeJs.Buffer.fromString)
      if !(path->executable) {
        path->NodeJsGaps.Fs.chmodSync(
          (path->NodeJsGaps.Fs.statSync).mode->Int.bitwiseAnd(0o777)->Int.bitwiseOr(0o755),
        )
      }
      Ok()
    } catch {
    | JsExn(error) =>
      Error(`it could not be written (${error->NodeJsGaps.Error.code->Option.getOr("no code")})`)
    }

  // What is printed for a file whose block is to be pasted by hand.
  let byHand = (reason, hook, project) =>
    `to be pasted by hand: ${reason}. Where the block goes in such a file is not guessed at. It belongs at the top level of the file (in no function, and before anything that ends the hook: an \`exec\`, an \`exit\`), where \`status\` is what the hook exits with${switch hook {
      | CheckSecrets_HookFiles.PreCommit => ""
      | PrePush => ", after the lines that read the refs of the push"
      }}. A file of the shape the block is put into, with the block:\n\n${CheckSecrets_HookFiles.whole(
        hook,
        project,
      )}`

  // One hook file written: whether the block is in place then, and the line that says
  // what was done.
  let install = (path, hook, project) =>
    switch path->read {
    | Error(reason) => Error(reason)
    | Ok(file) =>
      let written = (text, done) => path->write(text)->Result.map(() => (true, done))
      switch file->CheckSecrets_HookFiles.place(hook, project) {
      | Created(text) => text->written("created")
      | Added(text) => text->written("updated: the block is put before the last line")
      | Replaced(text) => text->written("updated: the block is written again")
      | Unchanged if path->executable => Ok((true, "unchanged"))
      | Unchanged =>
        file->Option.getOr("")->written("updated: the file is made executable, for git to run it")
      | ByHand(reason) => Ok((false, reason->byHand(hook, project)))
      }
    }

  // One hook file looked at, and nothing changed.
  let check = (path, hook, project) =>
    switch path->read {
    | Error(reason) => Error(reason)
    | Ok(None) => Ok((false, "there is no such file: run `check-secrets install-hooks`"))
    | Ok(Some(file)) =>
      switch file->CheckSecrets_HookFiles.matches(hook, project) {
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
let run = (~cwd, ~arguments, ~environment) =>
  switch arguments->parse {
  | None => (Usage, [])
  | Some({check: checking, hooksDir}) =>
    let located =
      CheckSecrets_Git.output(cwd, ["rev-parse", "--show-toplevel"], ~environment)
      ->Result.flatMap(top =>
        CheckSecrets_Git.output(
          cwd,
          ["rev-parse", "--show-prefix"],
          ~environment,
        )->Result.map(prefix => (
          top->String.trim,
          prefix->String.trim->String.replaceRegExp(/\/$/, ""),
        ))
      )
      ->Result.flatMap(((top, folder)) =>
        configured(~top, ~environment)->Result.map(configured => (top, folder, configured))
      )
    switch located {
    | Error(reason) => (CouldNot(`this is no worktree of a git repository (${reason})`), [])
    | Ok((top, folder, configured)) =>
      let project = folder == "" ? top : `${top}/${folder}`
      let values = top->projectIn(folder)
      switch hooksFolder(~top, ~project, ~hooksDir, ~configured) {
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
          switch checking ? path->check(hook, values) : path->install(hook, values) {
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
