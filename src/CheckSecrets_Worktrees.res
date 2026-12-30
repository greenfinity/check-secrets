// Where check-secrets looks: the worktree of the working directory, and, when that is a
// linked worktree (git worktree add), the main worktree of its repository as well.
//
// A linked worktree is a second checkout of the tracked files only: the env files, which
// git ignores, stay in the main worktree. So a check that reads only the worktree it runs
// in finds no env file in a linked one, and lets every commit made there through
// unchecked. From a linked worktree the env files of the main worktree are read too, and
// what is looked at, the staged changes, the tracked files or the commits, is the linked
// worktree's own.
//
// git gives a hook the place of the repository in variables of the environment (GIT_DIR,
// GIT_WORK_TREE, GIT_INDEX_FILE), and they may hold a path from a folder: a hook that
// changes into another folder leaves them as they are, and they name other paths then,
// or none. Two things follow, and both are here:
//   - Where the repository, the top of its working tree and its index are is told once
//     (`top`), and every git command about this worktree is run in its top folder, in the
//     environment that has the three as absolute paths.
//   - A git command about the main worktree must not run with them. `main` gives the
//     environment without the variables git itself names as tied to one repository's
//     place (git rev-parse --local-env-vars), but with those of them that carry
//     configuration.
type main = {
  // The top of the main worktree.
  root: string,
  // What git runs with there (CheckSecrets_Git).
  environment: CheckSecrets_Git.environment,
}

type t = {
  // The top of the worktree of the working directory: what is looked at is here.
  root: string,
  // What git runs with in this worktree: the environment of the check, with the
  // repository, the working tree and the index named by absolute paths.
  environment: CheckSecrets_Git.environment,
  // The main worktree, when the check runs in a linked one.
  main: option<main>,
}

%%private(
  // The lines git wrote, each a path.
  let lines = text => text->String.split("\n")->Array.filter(line => line != "")

  // A path git gave, from the folder it ran in.
  let from = (path, cwd) => NodeJs.Path.resolve([cwd, path])

  // Whether two paths are one folder: a link on the way to it does not make it another.
  let same = (one, other) => {
    let real = path =>
      switch path->NodeJsGaps.Fs.realpathSync {
      | real => real
      | exception JsExn(_) => path
      }
    one->real == other->real
  }

  // Whether a variable git names as tied to one repository says where that repository
  // is. Those that carry configuration (GIT_CONFIG_COUNT, GIT_CONFIG_PARAMETERS) are in
  // git's list too, and are kept: what a person or a container sets through them
  // (safe.directory, for one) holds for the main worktree as for the linked one.
  let placeOnly = name => !(name->String.startsWith("GIT_CONFIG"))
)

// What git answered when it was asked in a folder for the top of the worktree and for its
// git folder: the top, when that git folder is this one. None when git found another
// repository there, or did not answer with the two.
let topOf = (answered, ~asked, ~gitDir) =>
  switch answered {
  | [top, found] if found->from(asked)->same(gitDir) => Some(top)
  | _ => None
  }

%%private(
  // The lines a command printed, a path each, as they are: the line end after the last
  // one is no line.
  let printed = text => text->String.replaceRegExp(/\r?\n$/, "")->String.split("\n")
)

%%private(
  // The variables that name a path which git reads from a folder of its own choosing
  // when the path is not absolute: from the working directory, or from the top it found,
  // or first from the one and then from the other. From which folder such a path was
  // meant cannot be told, and the check says so. The last one holds several paths.
  let paths = [
    "GIT_COMMON_DIR",
    "GIT_OBJECT_DIRECTORY",
    "GIT_SHALLOW_FILE",
    "GIT_CONFIG_GLOBAL",
    "GIT_CONFIG_SYSTEM",
    "GIT_ALTERNATE_OBJECT_DIRECTORIES",
  ]

  // The first of them that names a path which is not absolute, and the path.
  let unclear = environment =>
    paths->Array.findMap(name =>
      environment
      ->CheckSecrets_Git.variables
      ->Dict.get(name)
      ->Option.getOr("")
      ->String.split(name == "GIT_ALTERNATE_OBJECT_DIRECTORIES" ? NodeJs.Path.delimiter : "\n")
      ->Array.find(path => path != "" && !(path->NodeJs.Path.isAbsolute))
      ->Option.map(path => (name, path))
    )
)

// git is told where the repository, its working tree and its index are by variables that
// may hold a path from a folder: GIT_DIR and GIT_WORK_TREE from the working directory,
// GIT_INDEX_FILE from the top of the working tree. A hook that changes into another
// folder leaves them as they are, and they name other paths then, or none: an index
// that is not there is an empty one for git, and a diff against it shows nothing of what
// is staged. So the three are told once, here, and every command after this is given
// them as absolute paths (`environment`) and is run in the top folder.
//
// The repository is the one git names from the working directory (rev-parse
// --absolute-git-dir), and the top is git's own answer (--show-toplevel) unless the
// environment makes the top depend on the working directory: with GIT_DIR set and no
// GIT_WORK_TREE git takes the working directory itself for the top, and a GIT_WORK_TREE
// that is no absolute path is read from the working directory. git sets the first for
// the hooks of a linked worktree (git worktree add), and the second, as `.`, for the
// hooks of a command that was given --git-dir and --work-tree: a hook that changes into
// a folder below the top would have the check look for the env files there, find none,
// and let the commit through.
//
// So in those two cases git is asked a second time without the two variables, which
// makes it look for the repository from the working directory upwards.
//   - It finds the same repository: the top it found is the top.
//   - It finds another repository: the working directory is in the working tree of that
//     one, and the top of the one the environment names cannot be told. An Error.
//   - It finds none, and the environment names the repository of a linked worktree, which
//     has its working tree around a `.git` file that leads to it: the working directory
//     is outside that tree. An Error.
//   - It finds none, for any other repository: one kept apart from its working tree,
//     which a person names with GIT_DIR (the files of a home folder, kept so). The folder
//     git says is the top only as long as nothing changed folder, and nothing in the
//     environment says whether something did. What says it is the index: at the top, the
//     files of the working tree are the very files the index took down, each at its
//     path. So the folder is taken for the top when at least one file of the index is
//     there as the index has it and none is so in a folder above it (`asIndexed`), and
//     else it is an Error.
//
// With an absolute GIT_WORK_TREE the top is said, and a GIT_DIR that is no absolute path
// is read by git from the working directory. git names the repository so to a hook at
// the top (.git): a hook that has changed into a repository inside the working tree, a
// submodule or a clone, has the same path name the inner repository. When the path
// names one repository from the working directory and another from the working tree, it
// is an Error, as for the index.
//
// An index that GIT_INDEX_FILE names by a path that is not absolute is read by git from
// the top it takes: from the top of the working tree, which is where git is when it
// names one for a hook (.git/index), and from the working directory when it takes that
// for the top (GIT_DIR alone, or a GIT_WORK_TREE of `.`). So such a path may be meant
// from either folder, and it is taken only when it can mean one file: when there is a
// file at one of the two places only, or the two are one file. When there is another
// file at each, which one is the index cannot be told: an Error. An index that is named
// and is not there is an Error too, never an empty index.
%%private(
  // A file of the index as `git ls-files -v -s` lists it: one git looks at in the working
  // tree (H), and no other: not one that is not checked out or that git was told to take
  // for unchanged (S, h), which it reports as unchanged wherever they are, and not one
  // of a merge that is not finished. A file or a link, and no submodule, whose folder git
  // takes for unchanged when no repository is in it.
  let lookedAt = /^H 1[02]0[0-7]{3} [0-9a-f]+ 0\t/

  // The folders above a folder, the nearest first, up to the root.
  let above = folder => {
    let rec from = (folder, found) => {
      let parent = folder->NodeJs.Path.dirname
      parent == folder ? found : from(parent, found->Array.concat([parent]))
    }
    from(folder, [])
  }

  // Whether this folder is the top of the working tree the index is of: a file of the
  // index is in it as the index has it, and none is so in a folder above it.
  //
  // At the top the files of the working tree are the very files the index took down,
  // each at its path. Deleted and changed files are not as the index has them, and
  // neither is a file that was only touched: one that is, of however many, is enough.
  // In a folder below the top none is, as long as git was not run there. But a git that
  // is run below the top with the same environment (a status, an add in the hook) takes
  // the files it finds there at the paths of the index for the index's own when what is
  // in them is the same, and writes them down as such: one of those is then in the
  // folder as the index has it. So is a hard link of a tracked file. What such a run
  // cannot do is take the other files of the index away from the top, where they still
  // are as the index has them: so a folder with the top above it is told from the top
  // by asking the folders above it the same question.
  //
  // git is asked for each folder in the environment that names it as the working tree.
  // What it could not look at in any of them is an Error.
  let asIndexed = (folder, ~environment) =>
    CheckSecrets_Git.output(
      folder,
      ["ls-files", "-z", "-v", "-s"],
      ~environment,
    )->Result.flatMap(listed => {
      let entries =
        listed
        ->String.split("\u0000")
        ->Array.filter(entry => lookedAt->RegExp.test(entry))
        ->Array.map(entry => entry->String.slice(~start=entry->String.indexOf("\t") + 1))
      let has = folder => {
        let named = environment->CheckSecrets_Git.variables->Dict.copy
        named->Dict.set("GIT_WORK_TREE", folder)
        CheckSecrets_Git.changedInTree(folder, ~environment=Some(named))->Result.map(changed => {
          let changed = changed->Set.fromArray
          entries->Array.some(path => !(changed->Set.has(path)))
        })
      }
      folder
      ->has
      ->Result.flatMap(here =>
        here
          ? folder
            ->above
            ->Array.reduce(
              Ok(false),
              (found, folder) => found->Result.flatMap(found => found ? Ok(true) : folder->has),
            )
            ->Result.map(higher => !higher)
          : Ok(false)
      )
    })
)

let top = (cwd, ~environment: CheckSecrets_Git.environment) => {
  let ask = (~environment) =>
    CheckSecrets_Git.output(
      cwd,
      ["rev-parse", "--absolute-git-dir", "--show-toplevel"],
      ~environment,
    )->Result.flatMap(text =>
      switch text->printed {
      | [repository, folder] => Ok((repository, folder))
      | _ => Error("git rev-parse did not name the repository and the top of its working tree")
      }
    )
  let variable = name => environment->CheckSecrets_Git.variables->Dict.get(name)->Option.getOr("")
  let workTree = variable("GIT_WORK_TREE")
  let gitDir = variable("GIT_DIR")
  // The two repositories a GIT_DIR that is no absolute path names, when it names two.
  let two = if (
    gitDir != "" &&
    !(gitDir->NodeJs.Path.isAbsolute) &&
    workTree != "" &&
    workTree->NodeJs.Path.isAbsolute
  ) {
    let fromTree = NodeJs.Path.resolve([workTree, gitDir])
    let fromHere = NodeJs.Path.resolve([cwd, gitDir])
    fromTree->NodeJs.Fs.existsSync && fromHere->NodeJs.Fs.existsSync && !(fromTree->same(fromHere))
      ? Some((fromTree, fromHere))
      : None
  } else {
    None
  }
  // With the working tree named by an absolute path and no GIT_DIR, git finds the
  // repository from the working directory: inside a repository that is in the working
  // tree, a clone or a submodule, it finds that inner one, and would show its changes
  // beside the env files of the outer one. The repository found from the working tree
  // itself has to be the same; when none is found from there, the tree is one that a
  // person names for the repository of the working directory.
  let ofTree = repository =>
    if gitDir == "" && workTree != "" && workTree->NodeJs.Path.isAbsolute {
      switch CheckSecrets_Git.output(
        workTree,
        ["rev-parse", "--absolute-git-dir"],
        ~environment=environment->CheckSecrets_Git.without(["GIT_WORK_TREE"]),
      ) {
      | Ok(found) =>
        switch found->printed {
        | [found] if !(found->same(repository)) => Some(found)
        | _ => None
        }
      | Error(_) => None
      }
    } else {
      None
    }
  let found = switch (environment->unclear, two) {
  | (Some((name, path)), _) =>
    Error(
      `${name} names a path that is not absolute (${path}): from which folder it is meant cannot be told`,
    )
  | (None, Some((fromTree, fromHere))) =>
    Error(
      `the repository that GIT_DIR names (${gitDir}) could be two: ${fromTree}, from the working tree GIT_WORK_TREE names, and ${fromHere}, from the working directory. Name it by an absolute path`,
    )
  | (None, None) =>
    ask(~environment)->Result.flatMap(((repository, folder)) =>
      if workTree == "" ? gitDir == "" : workTree->NodeJs.Path.isAbsolute {
        switch repository->ofTree {
        | Some(other) =>
          Error(
            `the working tree that GIT_WORK_TREE names (${workTree}) is in the working tree of another repository (${other}) than the one git finds from the working directory (${repository}). Name the repository by an absolute path in GIT_DIR`,
          )
        | None => Ok((repository, folder, true))
        }
      } else {
        switch ask(
          ~environment=environment->CheckSecrets_Git.without(["GIT_DIR", "GIT_WORK_TREE"]),
        ) {
        | Ok((found, top)) if found == repository => Ok((repository, top, true))
        | Ok((found, _)) =>
          Error(
            `the top of the working tree could not be told: the working directory, ${cwd}, is in the working tree of another repository (${found}) than the one GIT_DIR or GIT_WORK_TREE names (${repository})`,
          )
        // The mark of the repository of a linked worktree: the file that names the
        // repository it belongs to.
        | Error(_) if `${repository}/commondir`->NodeJs.Fs.existsSync =>
          Error(
            `the top of the working tree could not be told: GIT_DIR names the repository of a linked worktree (${repository}), and the working directory, ${cwd}, is not in that worktree`,
          )
        | Error(_) => Ok((repository, folder, false))
        }
      }
    )
  }
  found->Result.flatMap(((repository, folder, certain)) => {
    let told = environment->CheckSecrets_Git.variables->Dict.copy
    told->Dict.set("GIT_DIR", repository)
    told->Dict.set("GIT_WORK_TREE", folder)
    let index = switch told->Dict.get("GIT_INDEX_FILE")->Option.getOr("") {
    | "" => Ok()
    | named =>
      // An absolute path is itself from either folder.
      let fromTop = NodeJs.Path.resolve([folder, named])
      let fromHere = NodeJs.Path.resolve([cwd, named])
      let read = index => {
        told->Dict.set("GIT_INDEX_FILE", index)
        Ok()
      }
      switch (fromTop->NodeJs.Fs.existsSync, fromHere->NodeJs.Fs.existsSync) {
      | (true, false) => read(fromTop)
      | (false, true) => read(fromHere)
      | (true, true)
        if fromTop->NodeJsGaps.Fs.realpathSync == fromHere->NodeJsGaps.Fs.realpathSync =>
        read(fromTop)
      | (true, true) =>
        Error(
          `the index that GIT_INDEX_FILE names (${named}) could be two files: ${fromTop}, from the top of the working tree, and ${fromHere}, from the working directory. Name it by an absolute path`,
        )
      | (false, false) =>
        Error(
          `the index that GIT_INDEX_FILE names (${named}) is not there: ${fromTop} is no file. An index that is not there is no empty index`,
        )
      }
    }
    index->Result.flatMap(() =>
      if certain {
        Ok((folder, Some(told)))
      } else {
        // The folder is the top on git's word alone, which is the folder it was asked in.
        folder
        ->asIndexed(~environment=Some(told))
        ->Result.flatMap(
          there =>
            there
              ? Ok((folder, Some(told)))
              : Error(
                  `the top of the working tree could not be told: git does not find the repository that GIT_DIR names (${repository}) from the working directory, and takes that folder, ${folder}, for the top. No file of the index is there as the index has it, or one is in a folder above it: it may be a folder below the top. Run the check at the top, or name the top by an absolute path in GIT_WORK_TREE`,
                ),
        )
      }
    )
  })
}

%%private(
  // Whether the worktree with this top is a linked one: its git folder is then another
  // than the one of the repository, which all its worktrees share.
  let isLinked = (root, ~environment) =>
    CheckSecrets_Git.output(
      root,
      ["rev-parse", "--git-dir", "--git-common-dir"],
      ~environment,
    )->Result.flatMap(text =>
      switch text->lines {
      | [gitDir, commonDir] =>
        Ok((!(gitDir->from(root)->same(commonDir->from(root))), commonDir->from(root)))
      | _ => Error("git rev-parse did not name the git folder of the worktree")
      }
    )

  // Where git says the main worktree is: the first worktree of its list. None for a bare
  // repository, which has no main worktree, only linked ones.
  let listedMain = (root, ~environment) =>
    CheckSecrets_Git.output(
      root,
      ["worktree", "list", "--porcelain"],
      ~environment,
    )->Result.flatMap(text => {
      let first = text->String.split("\n\n")->Array.get(0)->Option.getOr("")->String.split("\n")
      switch first->Array.get(0) {
      | Some(line) if line->String.startsWith("worktree ") =>
        Ok(first->Array.includes("bare") ? None : Some(line->String.slice(~start=9)))
      | _ => Error("git worktree list did not name the main worktree")
      }
    })

  // The main worktree of a linked one, with the environment git runs with there. git is
  // asked in the folder its list names, and the top it answers with is the main worktree
  // when the git folder it finds there is the repository's own. That top need not be the
  // folder itself: of a submodule the list names the git folder, which is in the
  // repository above it, and git knows the worktree from there. Anything else is an
  // Error: where the env files are is then not known, and that is no "no".
  let mainOf = (root, commonDir, ~environment) =>
    switch root->listedMain(~environment) {
    | Error(reason) => Error(reason)
    | Ok(None) => Ok(None)
    | Ok(Some(path)) =>
      let notFound = why => Error(
        `this is a linked worktree, and the main worktree, where the env files are, was not found at ${path} (${why})`,
      )
      switch CheckSecrets_Git.output(root, ["rev-parse", "--local-env-vars"], ~environment) {
      | Error(reason) => Error(reason)
      | Ok(names) =>
        let environment =
          environment->CheckSecrets_Git.without(names->lines->Array.filter(placeOnly))
        switch CheckSecrets_Git.output(
          path,
          ["rev-parse", "--show-toplevel", "--git-dir"],
          ~environment,
        ) {
        | Error(reason) => notFound(reason)
        | Ok(answered) =>
          switch answered->lines->topOf(~asked=path, ~gitDir=commonDir) {
          | Some(root) => Ok(Some({root, environment}))
          | None => notFound("git finds another repository there")
          }
        }
      }
    }
)

// The worktree of this working directory, and the main worktree if it is a linked one.
// An Error when git could not say: outside a repository, or where the main worktree of a
// linked one cannot be found.
let find = (cwd, ~environment) =>
  cwd
  ->top(~environment)
  ->Result.flatMap(((root, environment)) =>
    root
    ->isLinked(~environment)
    ->Result.flatMap(((linked, commonDir)) =>
      linked ? root->mainOf(commonDir, ~environment) : Ok(None)
    )
    ->Result.map(main => {root, environment, main})
  )
