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
// GIT_INDEX_FILE), and in a linked worktree they name that worktree's git folder and
// index. Two things follow, and both are here:
//   - With GIT_DIR set and GIT_WORK_TREE not, git takes the folder it runs in for the top
//     of the worktree. A hook that has changed into a folder below the top (a package of
//     a monorepo) gets that folder named as the top. `top` asks again without GIT_DIR.
//   - A git command about the main worktree must not run with them. `main` gives the
//     environment without the variables git itself names as tied to one repository's
//     place (git rev-parse --local-env-vars).
type main = {
  // The top of the main worktree.
  root: string,
  // What git runs with there (CheckSecrets_Git).
  environment: CheckSecrets_Git.environment,
}

type t = {
  // The top of the worktree of the working directory: what is looked at is here.
  root: string,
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

  // The top of the worktree of this folder. git is asked as the check's environment has
  // it. When that names the git folder and no worktree, the answer is the folder itself,
  // wherever it is in the worktree: then git is asked once more without GIT_DIR, to find
  // the repository from the folder upwards, and its answer is taken when it found the
  // same git folder. Another one, or none: the first answer stands.
  let top = (cwd, ~environment) =>
    CheckSecrets_Git.output(
      cwd,
      ["rev-parse", "--show-toplevel"],
      ~environment,
    )->Result.map(given => {
      let given = given->String.trim
      let variables = environment->CheckSecrets_Git.variables
      switch (variables->Dict.get("GIT_DIR"), variables->Dict.get("GIT_WORK_TREE")) {
      | (Some(gitDir), None) =>
        switch CheckSecrets_Git.output(
          cwd,
          ["rev-parse", "--show-toplevel", "--git-dir"],
          ~environment=environment->CheckSecrets_Git.without(["GIT_DIR"]),
        )->Result.map(lines) {
        | Ok([found, foundGitDir]) if foundGitDir->from(cwd)->same(gitDir->from(cwd)) => found
        | _ => given
        }
      | _ => given
      }
    })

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

  // The main worktree of a linked one, with the environment git runs with there. It is
  // the main worktree only when git, asked in that folder, names it as the top of a
  // worktree whose git folder is the repository's own. Anything else is an Error: where
  // the env files are is then not known, and that is no "no".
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
        let environment = environment->CheckSecrets_Git.without(names->lines)
        switch CheckSecrets_Git.output(
          path,
          ["rev-parse", "--show-toplevel", "--git-dir"],
          ~environment,
        )->Result.map(lines) {
        | Ok([found, gitDir]) if found->same(path) && gitDir->from(path)->same(commonDir) =>
          Ok(Some({root: found, environment}))
        | Ok(_) => notFound("it is not the top of a worktree of this repository")
        | Error(reason) => notFound(reason)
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
  ->Result.flatMap(root =>
    root
    ->isLinked(~environment)
    ->Result.flatMap(((linked, commonDir)) =>
      linked ? root->mainOf(commonDir, ~environment) : Ok(None)
    )
    ->Result.map(main => {root, main})
  )
