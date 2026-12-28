// Which files hold the secrets check-secrets looks for, and how much of each. The rule is
// in this module and nowhere else in the check: the test of a file's name, what is read of
// a file by what git says of it, and the words an answer names the rule and the files
// with. Nothing here asks git or reads a file: CheckSecrets_Listing does, and hands what
// it was told to `planned`. The cases are in CheckSecrets_Files_vitest.res; those that
// need a repository, in CheckSecrets_Where_vitest.res.
//
// The rule. The env files of a worktree are .env and every .env.* (.env.local,
// .env.development, .env.test.local, …), in its top folder and in every folder below it;
// .env.example is never one of them. Of each, what is not committed on purpose is read:
//   - A file that is not committed is read whole: one git ignores, which is where a
//     repository keeps its secrets; one that is only untracked; one that is staged for its
//     first commit. An env file on its way into a commit is the very thing to stop.
//   - A file that is tracked although a rule ignores it is read whole too, committed or
//     not: it was added against the rule, which is a mistake by definition.
//   - A file that is committed and that no rule ignores (.env.development,
//     .env.production, .env.test of a repository that commits them on purpose) holds no
//     secret as it is committed: those values are in the tracked files by definition. Of
//     it only the values are read that its committed version does not have: a key that was
//     filled in on disk, or staged, in the place of a placeholder.
//
// What is left out of every env file that is read: the published values, those that an
// env file committed on purpose has in the last commit. A .env.local that repeats a
// setting of the committed .env.development holds no secret in it.
//
// A folder that git ignores as a whole (node_modules, the output of a build) is named by
// git once and not walked through. The env files directly in it are read, for the values
// that no env file has which is committed on purpose: a build copies such a file into its
// output. What is deeper in the folder is not looked for: it was installed or built.
let isSecretsFile = name =>
  name == ".env" || (name->String.startsWith(".env.") && name != ".env.example")

// The secrets files among the paths git names, each once, in the order they are read and
// named. git names a folder with a `/` after it: a folder is no env file, whatever its
// name (a Python virtualenv called .env).
let among = paths =>
  paths
  ->Array.filter(path => !(path->String.endsWith("/")) && path->NodeJs.Path.basename->isSecretsFile)
  ->Set.fromArray
  ->Set.toArray
  ->Array.toSorted(String.compare)

// What the staged changes do to a path, of what `git diff --cached --name-status` says.
type staged =
  // In the index and in no commit: staged for its first commit.
  | Added(string)
  // The file the last commit has at `from`, byte for byte, under a new name.
  | Renamed({from: string, path: string})
  // In the index in more than one version: a merge that is not finished.
  | Unmerged(string)
  // Changed, or of another type than in the last commit.
  | Changed(string)

// The staged changes of git's own list, the form with a NUL after each field: a status,
// then one path, or two after a rename. A deleted path is none: it is in the index no
// more.
let stagedOf = text => {
  let fields = text->String.split("\u0000")
  let rec from = (index, found) =>
    switch (fields->Array.get(index), fields->Array.get(index + 1), fields->Array.get(index + 2)) {
    | (Some(status), Some(from_), Some(path)) if status->String.startsWith("R") =>
      from(index + 3, found->Array.concat([Renamed({from: from_, path})]))
    | (Some("A"), Some(path), _) => from(index + 2, found->Array.concat([Added(path)]))
    | (Some("U"), Some(path), _) => from(index + 2, found->Array.concat([Unmerged(path)]))
    | (Some("D"), Some(_), _) => from(index + 2, found)
    | (Some(status), Some(path), _) if status != "" =>
      from(index + 2, found->Array.concat([Changed(path)]))
    | _ => found
    }
  from(0, [])
}

// What git and the folders say of the files of one worktree (CheckSecrets_Listing), by
// paths from its top.
type listed = {
  // Not tracked, and ignored: files, and with a `/` after them the folders that are
  // ignored as a whole.
  ignored: array<string>,
  // Not tracked, and not ignored either.
  untracked: array<string>,
  // Directly in a folder that is ignored as a whole.
  inIgnoredFolders: array<string>,
  // In the top folder, and neither a file nor a folder nor a link: a named pipe, which
  // git does not list.
  special: array<string>,
  // In the index.
  tracked: array<string>,
  // In the index although a rule ignores them.
  trackedThoughIgnored: array<string>,
  // What the staged changes do to the paths of the index.
  staged: array<staged>,
}

// How much of an env file is read. Of each, the published values are left out
// (CheckSecrets_Listing): what an env file that is committed on purpose has in the last
// commit.
type read =
  // Every value of it.
  | Whole
  // The values that the file the last commit has at this path does not have: no env file
  // to name when it has no such value.
  | NotCommitted({committedAt: string})
  // Every value of it, and no env file to name when all it has is published: a file in a
  // folder that is ignored as a whole, which may be the copy a build made of a committed
  // env file.
  | NotPublished

// An env file to read: its path from the top of its worktree; whether git tracks it, and
// so has a version of its own beside the one on disk; in a merge that is not finished it
// has more than one, and none is read as the staged one.
type file = {path: string, tracked: bool, unmerged: bool, read: read}

// The env files to read of what was listed, in the order they are read and named. Whether
// a committed env file was changed is not asked of git, which can be told to take a file
// for unchanged (a file marked to be skipped, a filter, a link): of every one that is
// committed on purpose the values are compared with those of its committed version.
let planned = (listed: listed) => {
  let tracked = listed.tracked->among
  let untracked = [listed.ignored, listed.untracked, listed.special]->Array.flat->among
  let stagedAs = path =>
    listed.staged->Array.find(staged =>
      switch staged {
      | Added(staged) | Unmerged(staged) | Changed(staged) | Renamed({path: staged}) =>
        staged == path
      }
    )
  [
    untracked
    ->Array.filter(path => !(tracked->Array.includes(path)))
    ->Array.map(path => {path, tracked: false, unmerged: false, read: Whole}),
    // Named by git one by one as well (a folder that has no tracked file yet): read whole.
    listed.inIgnoredFolders
    ->among
    ->Array.filter(path => !(tracked->Array.includes(path) || untracked->Array.includes(path)))
    ->Array.map(path => {path, tracked: false, unmerged: false, read: NotPublished}),
    tracked->Array.map(path => {
      let staged = path->stagedAs
      {
        path,
        tracked: true,
        unmerged: switch staged {
        | Some(Unmerged(_)) => true
        | _ => false
        },
        read: switch staged {
        | _ if listed.trackedThoughIgnored->Array.includes(path) => Whole
        | Some(Added(_)) => Whole
        | Some(Renamed({from})) => NotCommitted({committedAt: from})
        | Some(Unmerged(_)) | Some(Changed(_)) | None => NotCommitted({committedAt: path})
        },
      }
    }),
  ]
  ->Array.flat
  ->Array.toSorted((one, other) => String.compare(one.path, other.path))
}

// How an answer names an env file of which only what is not committed was read.
let changesOf = path => `${path} (its changes)`

// The secrets files read in one worktree: its top, their names as an answer gives them,
// and whether it is the main worktree of the linked one the check runs in.
type found = {root: string, paths: array<string>, ofMain: bool}

// How an answer names the files it read: by their paths from the top of their worktree.
// Those of the main worktree are named as its files, with where it is.
let named = found => {
  let names = (found: found) => found.paths->Array.join(", ")
  let ofMain = (found: found) => `${found->names} of the main worktree (${found.root})`
  switch found->Array.filter(({paths}) => paths != []) {
  | [{ofMain: false} as here, {ofMain: true} as main] =>
    `${here->names} of this worktree and ${main->ofMain}`
  | found =>
    found->Array.map(found => found.ofMain ? found->ofMain : found->names)->Array.join(", ")
  }
}

// Why nothing was looked for where there is no such file: in the worktree with this top,
// and in the main worktree as well when the check runs in a linked one.
let noneIn = (root, ~main=?) =>
  `there is no .env or .env.* to read in ${root}${main->Option.mapOr("", main =>
      `, nor in the main worktree ${main}`
    )} (.env.example is not read, nor what is committed of an env file that no rule ignores)`

// Why an env file is not read when its bytes are no UTF-8 text (CheckSecrets_Values): as
// what it is named, and the number of the first line that has such bytes.
let notText = (name, ~line) =>
  `${name} is not UTF-8 text: its line ${line->Int.toString} has bytes that are no UTF-8, or a NUL byte, as a file in UTF-16 has. Its values cannot be read as they are: save the file as UTF-8`

// The same of the staged version of a tracked env file, which a commit would take.
let stagedNotText = (path, ~line) =>
  `the staged ${path} is not UTF-8 text: its line ${line->Int.toString} has bytes that are no UTF-8, or a NUL byte, as a file in UTF-16 has. Its values cannot be read as they are, and a commit would take it: save the file as UTF-8 and stage it again (git add), or take it out of what is staged`
