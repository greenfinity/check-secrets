// Which files hold the secrets check-secrets looks for. The rule is in this module and
// nowhere else in the check: the test of a file's name, what git is asked for the files of
// a worktree, and the words an answer names the rule and the files with. Its cases are in
// CheckSecrets_Files_vitest.res; those that need a repository, in
// CheckSecrets_Where_vitest.res.
//
// The rule: the env files of a worktree, .env and every .env.* (.env.local,
// .env.development, .env.test.local, …), in its top folder and in every folder below it,
// that are not committed. That is an env file git ignores, which is where a repository
// keeps its secrets; and also one that is only untracked, or staged for its first commit:
// an env file on its way into a commit is the very thing the check is there for. An env
// file that is committed (.env.development, .env.production, .env.test of a repository
// that commits them on purpose) is not read: its values are no secrets, and they are in
// the tracked files by definition. Nor is .env.example read, committed or not.
//
// A folder that git ignores as a whole (node_modules, the output of a build) is not
// looked into: git names it once and does not walk through it, and neither does the
// check. What is in it was installed or built, a copy of a committed env file among it.
let isSecretsFile = name =>
  name == ".env" || (name->String.startsWith(".env.") && name != ".env.example")

// What git is asked for the files of a worktree that are not committed: three lists of
// paths from its top, each ended by a NUL. None of them walks through a folder that is
// ignored as a whole, so they cost as much in a repository with a large node_modules as in
// one without.
%%private(
  let listings = [
    // Not tracked, and ignored. --directory: a folder ignored as a whole is named once,
    // with a `/` after it, and not walked through.
    ["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"],
    // Not tracked, and not ignored either: nothing keeps it out of the next `git add`.
    ["ls-files", "-z", "--others", "--exclude-standard"],
    // Staged, and in no commit yet.
    ["diff", "--cached", "--name-only", "--diff-filter=A", "--no-renames", "-z"],
  ]

  // A folder is named with a `/` after it. One that has the name of an env file stays in
  // the list as that file: it cannot be read, and the check says so, as it does for any
  // env file it cannot read.
  let withoutSlash = path =>
    path->String.endsWith("/") ? path->String.slice(~start=0, ~end=-1) : path
)

// The secrets files among the paths git names, each once, in the order they are read and
// named.
let among = paths =>
  paths
  ->Array.map(withoutSlash)
  ->Array.filter(path => path->NodeJs.Path.basename->isSecretsFile)
  ->Set.fromArray
  ->Set.toArray
  ->Array.toSorted(String.compare)

// The secrets files of the worktree with this top, by their paths from it. An Error when
// git could not list them: then nothing is known of them, and that is no "no".
let notCommitted = (root, ~environment) =>
  listings
  ->Array.reduce(Ok([]), (paths, args) =>
    paths->Result.flatMap(paths =>
      CheckSecrets_Git.output(root, args, ~environment)->Result.map(
        listed => paths->Array.concat(listed->String.split("\u0000")),
      )
    )
  )
  ->Result.map(among)

// The secrets files found in one worktree: its top, their paths from it, and whether it
// is the main worktree of the linked one the check runs in.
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
    )} (.env.example is not read, nor an env file that is committed)`
