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
//     deeper, and none into a folder that is a repository of its own (it has a .git);
//   - of the top folder, the names that are neither a file nor a folder nor a link: a
//     named pipe some tools keep an .env as, which git does not list;
//   - the tracked files (git ls-files --cached), and which of those with the name of an
//     env file a rule ignores (git check-ignore);
//   - what the staged changes do to the index (git diff --cached), a file the last commit
//     has byte for byte under another name told apart from a new one;
//   - of each tracked env file the staged version, and the committed one of a file that
//     is committed on purpose, all in one run of git (cat-file --batch). Whether such a
//     file was changed is not asked: git can be told to take a file for unchanged
//     (git update-index --skip-worktree, a filter, a link that is committed), so the
//     values on disk are always compared with the committed ones. Those are read as git
//     stores them, with no filter of the repository run on them: what a reader of the
//     repository sees is the stored text, and a value that is plain only on disk (a file
//     git keeps encrypted) is a secret to them.
//
// The values that the env files committed on purpose have in the last commit are
// published. They are left out of what is looked for of every env file, whichever has
// them as well (`publishedBy`).
//
// An env file on disk is read as UTF-8 text, and only as that: of bytes that are no such
// text the values cannot be told, and that is an Error too (CheckSecrets_Values.textOf).
// The versions git has of a tracked env file, the staged one and the committed one, are
// read as the text their bytes give, whatever they are: the committed one is what it is
// until the next commit, and git may store a file through a filter, encrypted, and a run
// that stopped at it would stop every commit, the one that repairs the file among them.
// What is no UTF-8 in a version gives values that are in no file: nothing is left out
// for them, and nothing found. One such version is an Error all the same
// (`stagedUnread`): a staged version that is no UTF-8 text, that the last commit does
// not have and that git stores through no filter. A commit would take it, its values
// cannot be told, and a person can stage the file again once it is saved as UTF-8.

// An env file that was read: as an answer names it, the values to look for of it, and
// those of its values that are not looked for because they are published: an env file
// that is committed on purpose has them. `named` and `staged` are the values to look for
// once more, each with what tells it (CheckSecrets_Values): what a "yes" names a value
// by. `named`: those of the file on disk; `staged`: those of the staged version of a
// tracked file, which can be others.
type read = {
  name: string,
  values: array<string>,
  published: array<string>,
  named: array<CheckSecrets_Values.named>,
  staged: array<CheckSecrets_Values.named>,
}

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
        // A repository of its own, a clone or another worktree kept in an ignored
        // folder: its env files are its own, and it commits what it will.
        | names if names->Array.includes(".git") => Ok(found)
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
                        )->Result.map(
                          (staged): CheckSecrets_Files.listed => {
                            ignored,
                            untracked,
                            inIgnoredFolders,
                            special,
                            tracked,
                            trackedThoughIgnored,
                            staged: staged->CheckSecrets_Files.stagedOf,
                          },
                        ),
                    ),
                ),
            ),
        )
      )
    )
  }

  // The values of a text of an env file, each with what tells it.
  let valuesOf = (path, text) =>
    switch text->CheckSecrets_Values.namedOf {
    | values => Ok(values)
    | exception JsExn(error) => path->unread(error->codeOf)
    }

  // The values of the file on disk. None for these codes, which say that it is no file
  // to read: any other failure is an Error, and so is a file that is no UTF-8 text.
  let onDisk = (root, path, ~noFile) =>
    switch NodeJs.Path.join2(root, path)->NodeJs.Fs.readFileSync->CheckSecrets_Values.textOf {
    | Ok(text) => path->valuesOf(text)->Result.map(values => Some(values))
    | Error(line) => Error(path->CheckSecrets_Files.notText(~line))
    | exception JsExn(error) =>
      switch error->codeOf {
      | Some(code) if noFile->Array.includes(code) => Ok(None)
      | code => path->unread(code)
      }
    }

  // A value as it is compared with the published ones: without the spaces around it, and
  // with the line ends of a value of several lines as one kind. git checks a file out
  // with other line ends than it stores (core.autocrlf, the eol attribute): the value on
  // disk is the committed one all the same.
  let plain = value => value->String.trim->String.replaceAllRegExp(/\r\n/g, "\n")

  // These values apart: those to look for, and those that are published, which an env
  // file has that is committed on purpose.
  let apart = (values: array<CheckSecrets_Values.named>, ~published) =>
    values->Array.partition(({value}) => !(published->Set.has(value->plain)))

  // An env file that is read: of its values to look for and its published ones, and of
  // the values of the file on disk and of the staged version, of which those to look for
  // are kept.
  let readAs = (
    name,
    (values: array<CheckSecrets_Values.named>, leftOut),
    ~disk,
    ~staged,
    ~published,
  ) => {
    let kept = values => values->apart(~published)->Pair.first
    {
      name,
      values: values->Array.map(({value}) => value),
      published: leftOut->Array.map(({value}: CheckSecrets_Values.named) => value),
      named: disk->kept,
      staged: staged->kept,
    }
  }

  // The names git is asked the versions of a tracked env file by: the staged one, and
  // the committed one of a file that is committed on purpose.
  let versionsOf = ({path, read}: CheckSecrets_Files.file) =>
    [`:0:${path}`]->Array.concat(
      switch read {
      | NotCommitted({committedAt}) => [`HEAD:${committedAt}`]
      | Whole | NotPublished => []
      },
    )

  // The name git is asked by for what the last commit has of a tracked env file, of
  // whichever kind: to know whether the staged version is the committed one.
  let lastOf = ({path, read}: CheckSecrets_Files.file) =>
    switch read {
    | NotCommitted({committedAt}) => `HEAD:${committedAt}`
    | Whole | NotPublished => `HEAD:${path}`
    }

  // The first tracked env file whose staged version cannot be read and has to be: one
  // that is no UTF-8 text, that the last commit does not have byte for byte, and that
  // git stores through no filter; with the number of the line that has such bytes.
  // `bytes` gives what git has at a name.
  let stagedUnread = (root, files, ~bytes, ~environment) => {
    let unread = files->Array.filterMap(({path} as file: CheckSecrets_Files.file) =>
      switch bytes(`:0:${path}`) {
      | Some(staged) =>
        switch staged->CheckSecrets_Values.textOf {
        | Ok(_) => None
        | Error(line) =>
          switch bytes(file->lastOf) {
          | Some(last) if last->NodeJs.Buffer.equals(staged) => None
          | _ => Some((path, line))
          }
        }
      | None => None
      }
    )
    CheckSecrets_Git.filtered(
      root,
      unread->Array.map(((path, _)) => path),
      ~environment,
    )->Result.map(filtered => unread->Array.find(((path, _)) => !(filtered->Array.includes(path))))
  }

  // The text of the committed version of an env file that is committed on purpose. None
  // for any other file, and where the last commit has no such file. `version` gives the
  // text git has at a name, None when it has none.
  let committed = ({read}: CheckSecrets_Files.file, ~version) =>
    switch read {
    | NotCommitted({committedAt}) => version(`HEAD:${committedAt}`)
    | Whole | NotPublished => None
    }

  // The published values: every value that an env file has in the last commit which is
  // committed on purpose, one that is tracked and that no rule ignores. They are in the
  // repository for all to see, in that file, and are no secret in whichever env file
  // they stand as well: a setting that .env.development and a .env.local share, the copy
  // a build made, a link to a committed env file. An env file that is tracked although a
  // rule ignores it publishes nothing: it is a mistake. Nor does what is only staged.
  let publishedBy = (files, ~version) =>
    files
    ->Array.reduce(Ok([]), (all, file: CheckSecrets_Files.file) =>
      all->Result.flatMap(all =>
        switch file->committed(~version) {
        | None => Ok(all)
        | Some(text) =>
          file.path
          ->valuesOf(text)
          ->Result.map(values => all->Array.concat(values->Array.map(({value}) => value->plain)))
        }
      )
    )
    ->Result.map(Set.fromArray)

  // A tracked env file as it is read: the version on disk, when the file is there, and
  // the staged one, which is what a commit takes, whatever the file on disk was changed
  // to since; without the published values. Of a file that is committed on purpose that
  // leaves its changes, and None when it has none.
  let tracked = (root, {path, unmerged} as file: CheckSecrets_Files.file, ~version, ~published) => {
    let staged = switch version(`:0:${path}`) {
    | Some(text) => path->valuesOf(text)
    // In a merge that is not finished the index has no one version of the file.
    | None if unmerged => Ok([])
    | None => Error(`the staged ${path} could not be read`)
    }
    root
    ->onDisk(path, ~noFile=["ENOENT", "EISDIR"])
    ->Result.flatMap(disk => staged->Result.map(staged => (disk->Option.getOr([]), staged)))
    ->Result.map(((disk, staged)) => {
      let read = disk->Array.concat(staged)->apart(~published)
      switch (file->committed(~version), read) {
      | (Some(_), ([], _)) => None
      | (Some(_), read) =>
        Some(path->CheckSecrets_Files.changesOf->readAs(read, ~disk, ~staged, ~published))
      // No such file in the last commit, or one that is there by mistake: read whole.
      | (None, read) => Some(path->readAs(read, ~disk, ~staged, ~published))
      }
    })
  }

  // An env file git does not track, as it is read: the file on disk, without the
  // published values. A link that leads to a folder is no env file, as a folder is none.
  // A file in a folder that is ignored as a whole is none either when all it has is
  // published: the copy a build made of a committed env file.
  let untracked = (root, {path, read}: CheckSecrets_Files.file, ~published) =>
    root
    ->onDisk(path, ~noFile=["EISDIR"])
    ->Result.map(values =>
      values->Option.flatMap(disk => {
        let apart = disk->apart(~published)
        switch (read, apart) {
        | (NotPublished, ([], _)) => None
        | _ => Some(path->readAs(apart, ~disk, ~staged=[], ~published))
        }
      })
    )

  // Each of these files with what `read` gives of it, the first Error instead.
  let each = (files, read) =>
    files->Array.reduce(Ok([]), (all, file: CheckSecrets_Files.file) =>
      all->Result.flatMap(all => file->read->Result.map(read => all->Array.concat([(file, read)])))
    )
)

// The env files of the worktree with this top that are read, with their values, in the
// order they are named. Every list is asked for and every file is read before anything is
// answered.
let readIn = (root, ~environment) =>
  root
  ->listed(~environment)
  ->Result.map(CheckSecrets_Files.planned)
  ->Result.flatMap(files => {
    let ofGit = files->Array.filter(({tracked}) => tracked)
    let names =
      ofGit
      ->Array.flatMap(file => file->versionsOf->Array.concat([file->lastOf]))
      ->Set.fromArray
      ->Set.toArray
    CheckSecrets_Git.blobBytes(root, names, ~environment)
    ->Result.flatMap(found => {
      let found = Map.fromArray(
        names->Array.mapWithIndex(
          (name, index) => (name, found->Array.get(index)->Option.flatMap(bytes => bytes)),
        ),
      )
      let bytes = name => found->Map.get(name)->Option.flatMap(bytes => bytes)
      root
      ->stagedUnread(ofGit, ~bytes, ~environment)
      ->Result.flatMap(
        unread =>
          switch unread {
          | Some((path, line)) => Error(path->CheckSecrets_Files.stagedNotText(~line))
          | None => Ok(found)
          },
      )
    })
    ->Result.flatMap(found => {
      // Each version as the text its bytes give.
      let texts = Map.fromArray(
        names->Array.map(
          name => (
            name,
            found
            ->Map.get(name)
            ->Option.flatMap(bytes => bytes)
            ->Option.map(bytes => bytes->NodeJs.Buffer.toString),
          ),
        ),
      )
      let version = name => texts->Map.get(name)->Option.flatMap(text => text)
      ofGit
      ->publishedBy(~version)
      ->Result.flatMap(
        published =>
          files->each(
            file =>
              file.tracked
                ? root->tracked(file, ~version, ~published)
                : root->untracked(file, ~published),
          ),
      )
      ->Result.map(read => read->Array.filterMap(((_, read)) => read))
    })
  })
