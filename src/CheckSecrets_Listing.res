// What git and the folders of a worktree say of its env files, and the values read of
// them. Which files are read, and how much of each, is the rule of CheckSecrets_Files:
// here git is asked, the folders are looked into, and the files are read as that rule
// says. Whatever could not be asked or read is an Error, which the check reports as
// "could not look": a list that is not all of it, or a file that is not read, is no "no".
//
// What is asked, each at the top of the worktree, by paths from it:
//   - the files that are not tracked, ignored and not (git ls-files --others). A folder
//     that is ignored as a whole is named once and not walked through, so this costs as
//     much in a repository with a large node_modules as in one without;
//   - of each folder that is ignored as a whole, the names directly in it: one look, no
//     deeper;
//   - of the top folder, the names that are neither a file nor a folder nor a link: a
//     named pipe some tools keep an .env as, which git does not list;
//   - the tracked files (git ls-files --cached), and which of those with the name of an
//     env file a rule ignores (git check-ignore);
//   - what the staged changes do to the index (git diff --cached), a file the last commit
//     has byte for byte under another name told apart from a new one;
//   - which tracked files are on disk not as the index has them (git diff-files).

// An env file that was read: as an answer names it, and the values to look for of it.
type read = {name: string, values: array<string>}

%%private(
  // The paths of a list of git's, each ended by a NUL.
  let paths = text => text->String.split("\u0000")->Array.filter(path => path != "")

  let codeOf = error => error->NodeJsGaps.Error.code

  // Why a file is not read.
  let unread = (path, code) => Error(
    `${path} could not be read (${code->Option.getOr("it is not an env file")})`,
  )

  // The env files directly in each folder git named as ignored as a whole. A folder that
  // cannot be opened is passed over, as it was before git named it: it is not this
  // person's to read (the data of a container, for one), and git does not open it either.
  let inIgnoredFolders = (root, ignored) =>
    ignored
    ->Array.filter(path => path->String.endsWith("/"))
    ->Array.reduce(Ok([]), (found, folder) =>
      found->Result.flatMap(found =>
        switch NodeJs.Path.join2(root, folder)->NodeJs.Fs.readdirSync {
        | names =>
          Ok(
            found->Array.concat(
              names
              ->Array.filter(CheckSecrets_Files.isSecretsFile)
              ->Array.map(name => `${folder}${name}`),
            ),
          )
        | exception JsExn(error) =>
          switch error->codeOf {
          | Some("EACCES") | Some("EPERM") | Some("ENOENT") | Some("ENOTDIR") => Ok(found)
          | code =>
            Error(`the folder ${folder} could not be listed (${code->Option.getOr("undefined")})`)
          }
        }
      )
    )

  // The names with the name of an env file in the top folder that are neither a file nor
  // a folder nor a link. git lists none of these, tracked or not: without this look a
  // .env that is a named pipe would be passed over.
  let special = root =>
    switch root->NodeJs.Fs.readdirSync {
    | names =>
      Ok(
        names
        ->Array.filter(CheckSecrets_Files.isSecretsFile)
        ->Array.filter(name =>
          switch NodeJs.Fs.lstatSync(#String(NodeJs.Path.join2(root, name))) {
          | stats =>
            !(
              stats->NodeJs.Fs.Stats.isFile ||
              stats->NodeJs.Fs.Stats.isDirectory ||
              stats->NodeJs.Fs.Stats.isSymbolicLink
            )

          | exception JsExn(_) => false
          }
        ),
      )
    | exception JsExn(error) =>
      Error(
        `the files of the repository's folder could not be listed (${error
          ->codeOf
          ->Option.getOr("undefined")})`,
      )
    }

  // Which of these tracked paths a rule ignores. git ends this with 1 when it is none.
  let ignoredAmong = (root, tracked, ~environment) =>
    tracked == []
      ? Ok([])
      : CheckSecrets_Git.whole(
          root,
          ["check-ignore", "--no-index", "-z", "--stdin"],
          ~environment,
          ~input=tracked->Array.map(path => `${path}\u0000`)->Array.join(""),
          ~accepted=[0, 1],
        )->Result.map(paths)

  // What git and the folders say of the worktree with this top.
  let listed = (root, ~environment): result<CheckSecrets_Files.listed, string> => {
    let list = args => CheckSecrets_Git.whole(root, args, ~environment)->Result.map(paths)
    list([
      "ls-files",
      "-z",
      "--others",
      "--ignored",
      "--exclude-standard",
      "--directory",
    ])->Result.flatMap(ignored =>
      list(["ls-files", "-z", "--others", "--exclude-standard"])->Result.flatMap(untracked =>
        root
        ->inIgnoredFolders(ignored)
        ->Result.flatMap(
          inIgnoredFolders =>
            root
            ->special
            ->Result.flatMap(
              special =>
                list(["ls-files", "-z", "--cached"])
                ->Result.map(CheckSecrets_Files.among)
                ->Result.flatMap(
                  tracked =>
                    root
                    ->ignoredAmong(tracked, ~environment)
                    ->Result.flatMap(
                      trackedThoughIgnored =>
                        CheckSecrets_Git.output(
                          root,
                          ["diff", "--cached", "--name-status", "--find-renames=100%", "-z"],
                          ~environment,
                        )
                        ->Result.map(CheckSecrets_Files.stagedOf)
                        ->Result.flatMap(
                          staged =>
                            CheckSecrets_Git.output(
                              root,
                              ["diff-files", "--name-only", "-z"],
                              ~environment,
                            )->Result.map(
                              (changed): CheckSecrets_Files.listed => {
                                ignored,
                                untracked,
                                inIgnoredFolders,
                                special,
                                tracked,
                                trackedThoughIgnored,
                                staged,
                                changedOnDisk: changed->paths,
                              },
                            ),
                        ),
                    ),
                ),
            ),
        )
      )
    )
  }

  // The values of a text of an env file.
  let valuesOf = (path, text) =>
    switch text->CheckSecrets_Values.valuesOf {
    | values => Ok(values)
    | exception JsExn(error) => path->unread(error->codeOf)
    }

  // The text of the file on disk. None for these codes, which say that it is no file to
  // read: any other failure is an Error.
  let onDisk = (root, path, ~noFile) =>
    switch NodeJs.Path.join2(root, path)->NodeJs.Fs.readFileSync->NodeJs.Buffer.toString {
    | text => Ok(Some(text))
    | exception JsExn(error) =>
      switch error->codeOf {
      | Some(code) if noFile->Array.includes(code) => Ok(None)
      | code => path->unread(code)
      }
    }

  // The values of a text, when there is one.
  let valuesIf = (path, text) => text->Option.mapOr(Ok([]), text => path->valuesOf(text))

  // An env file that is read, by the rule of CheckSecrets_Files. None when there is
  // nothing of it to read: a folder in its place, or a committed file with no value that
  // its committed version does not have.
  let read = (root, {path, tracked, unmerged, read}: CheckSecrets_Files.file, ~environment) =>
    if !tracked {
      // A link that leads to a folder is no env file, as a folder is none.
      root
      ->onDisk(path, ~noFile=["EISDIR"])
      ->Result.flatMap(text =>
        switch text {
        | None => Ok(None)
        | Some(text) => path->valuesOf(text)->Result.map(values => Some({name: path, values}))
        }
      )
    } else {
      // The version on disk, when the file is there, and the staged one: what would be
      // committed is the staged one, whatever the file on disk was changed to since.
      let staged = switch CheckSecrets_Git.output(
        root,
        ["cat-file", "blob", `:0:${path}`],
        ~environment,
      ) {
      | Ok(text) => Ok(Some(text))
      | Error(_) if unmerged => Ok(None)
      | Error(reason) => Error(`the staged ${path} could not be read (${reason})`)
      }
      root
      ->onDisk(path, ~noFile=["ENOENT", "EISDIR"])
      ->Result.flatMap(disk => path->valuesIf(disk))
      ->Result.flatMap(disk =>
        staged
        ->Result.flatMap(staged => path->valuesIf(staged))
        ->Result.map(staged => disk->Array.concat(staged))
      )
      ->Result.flatMap(values =>
        switch read {
        | Whole => Ok(Some({name: path, values}))
        | NotCommitted({committedAt}) =>
          // No such file in the last commit: nothing of it is committed, and it is read
          // whole.
          switch CheckSecrets_Git.output(
            root,
            ["cat-file", "blob", `HEAD:${committedAt}`],
            ~environment,
          ) {
          | Error(_) => Ok(Some({name: path, values}))
          | Ok(committed) =>
            path
            ->valuesOf(committed)
            ->Result.map(committed => {
              let committed = committed->Array.map(value => value->String.trim)
              switch values->Array.filter(
                value => !(committed->Array.includes(value->String.trim)),
              ) {
              | [] => None
              | values => Some({name: path->CheckSecrets_Files.changesOf, values})
              }
            })
          }
        }
      )
    }
)

// The env files of the worktree with this top that are read, with their values, in the
// order they are named. Every list is asked for and every file is read before anything is
// answered.
let readIn = (root, ~environment) =>
  root
  ->listed(~environment)
  ->Result.map(CheckSecrets_Files.planned)
  ->Result.flatMap(files =>
    files->Array.reduce(Ok([]), (all, file) =>
      all->Result.flatMap(
        all =>
          root
          ->read(file, ~environment)
          ->Result.map(read => read->Option.mapOr(all, read => all->Array.concat([read]))),
      )
    )
  )
