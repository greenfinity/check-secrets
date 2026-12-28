// Is a secret of the env files in what is about to be committed?
//
//   check-secrets                 the staged changes (run it before every commit)
//   check-secrets --tree          every tracked file as it is on disk, and the staged changes
//   check-secrets --commits A..B  the changes and messages of these commits, e.g. main..HEAD
//
// Which env files hold the secrets is the rule of one module, CheckSecrets_Files, and is
// said there only: those of the worktree, in whatever folder, that are not committed. In
// a linked worktree, which has none, the env files of the main worktree are read as well
// (CheckSecrets_Worktrees). It looks for the value of every variable of each, whatever
// its name, 8 characters or longer, in the repository of the working directory. The env
// files are read only to know what must not get out. How a file's values are read, by
// Node's parser and as the shell cuts them, is in CheckSecrets_Values.
//
// A key that is only exported in the shell is in no file, and is not looked for.
//
// It prints "yes" or "no", never a value or the line that holds one.
//
// What it cannot find: a value that is not there as it stands in the file, byte for byte:
// one split across lines, or encoded (base64, URL-encoded, escaped, compressed). A "no" is
// about the plain value only.
//
//   exit 0  "no": the values were looked for and none is there; or there is no such env
//           file, or no value in any, and it says that nothing was looked for
//   exit 1  "yes": a value is there
//   exit 2  it could not look: git failed (a wrong range, not a repository), a file could
//           not be read, the main worktree of a linked one was not found, the arguments
//           are wrong. Never reported as "no".
//
// These are the statuses of the command, bin/check-secrets.mjs. It runs the compiled
// entry point in a process of its own. The entry point's own statuses for "no" and "yes"
// are others (`no` and `yes` below), and the command answers "could not look" itself,
// with exit 2, when the entry point ended with any status that is no answer: node could
// not load it, something was thrown, nothing ran. The modules: the arguments
// (CheckSecrets_Arguments), where it looks (CheckSecrets_Worktrees), which files
// (CheckSecrets_Files), their values (CheckSecrets_Values), the search
// (CheckSecrets_Searcher), git (CheckSecrets_Git), the three things looked at
// (CheckSecrets_Modes), and the entry point (CheckSecrets_Main), which only calls `main`
// here.

// What the check answers. Each carries what its line says after the first words.
type answer =
  // The values were looked for and none is there: of which files, in what.
  | No({files: string, what: string})
  // A value is there.
  | Yes({files: string, what: string})
  // There was no value to look for: why.
  | NothingLookedFor(string)
  // It could not look: why. Never a "no".
  | CouldNotLook(string)
  // The arguments are wrong.
  | Usage

// The statuses the process ends with for "yes" and for "no", which the command knows and
// turns into 1 and 0. Neither is what node ends with by itself: 1 when it cannot load a
// module or when something was thrown, 0 when it ran a file that did nothing, an empty or
// a cut-off one. Those are no answers.
let yes = 20
let no = 21

// The status the process of the check ends with: `no` when nothing was looked for too,
// which the command exits with 0 for as well. The command hands on 2, and reports any
// status but these three as "could not look", with exit 2.
let status = answer =>
  switch answer {
  | No(_) | NothingLookedFor(_) => no
  | Yes(_) => yes
  | CouldNotLook(_) | Usage => 2
  }

// The one line the check prints. It holds no value of an env file.
let line = answer =>
  switch answer {
  | No({files, what}) => `no: no value of ${files} is in ${what}`
  | Yes({files, what}) =>
    `yes: a value of ${files} is in ${what}. Do not commit or push it; take it out first.`
  | NothingLookedFor(reason) => `nothing was looked for: ${reason}`
  | CouldNotLook(reason) => `check-secrets: could not look: ${reason}`
  | Usage => CheckSecrets_Arguments.usage
  }

%%private(
  // An answer goes to the standard output; that it could not look, to the standard error.
  let print = answer =>
    switch answer {
    | No(_) | Yes(_) | NothingLookedFor(_) => Console.log(answer->line)
    | CouldNotLook(_) | Usage => Console.error(answer->line)
    }

  // The code of an error of the file system, as a message names it.
  let codeOf = (error, ~otherwise) => error->NodeJsGaps.Error.code->Option.getOr(otherwise)

  // The secrets files of the worktree the check runs in, and of the main worktree when
  // that is another. Both are listed before anything is answered: a list git could not
  // give is no "no".
  let filesOf = ({root, main}: CheckSecrets_Worktrees.t, ~environment) => {
    let foundIn = (root, ~environment, ~ofMain) =>
      root
      ->CheckSecrets_Files.notCommitted(~environment)
      ->Result.map((paths): CheckSecrets_Files.found => {root, paths, ofMain})
    switch (root->foundIn(~environment, ~ofMain=false), main) {
    | (Error(reason), _) => Error(reason)
    | (Ok(here), None) => Ok([here])
    | (Ok(here), Some({root, environment})) =>
      root->foundIn(~environment, ~ofMain=true)->Result.map(main => [here, main])
    }
  }

  // The values of these files. Every file is read before anything is answered: one that
  // cannot be read is no "no".
  let valuesIn = (found: array<CheckSecrets_Files.found>) =>
    found
    ->Array.flatMap(({root, paths, ofMain}) => paths->Array.map(path => (root, path, ofMain)))
    ->Array.reduce(Ok([]), (values, (root, path, ofMain)) =>
      values->Result.flatMap(values =>
        switch NodeJs.Path.join2(root, path)
        ->NodeJs.Fs.readFileSync
        ->NodeJs.Buffer.toString
        ->CheckSecrets_Values.valuesOf {
        | found => Ok(values->Array.concat(found))
        | exception JsExn(error) =>
          Error(
            CouldNotLook(
              `${path}${ofMain ? " of the main worktree" : ""} could not be read (${error->codeOf(
                  ~otherwise="it is not an env file",
                )})`,
            ),
          )
        }
      )
    )

  // Looks at what the mode names, and says what that was.
  let look = async (mode: CheckSecrets_Arguments.t, ~root, ~search, ~environment) =>
    switch mode {
    | Staged =>
      (await CheckSecrets_Modes.staged(root, search, ~environment))->Result.map(() =>
        "the staged changes"
      )
    | Tree =>
      switch CheckSecrets_Modes.tree(root, search, ~environment) {
      | Error(reason) => Error(reason)
      | Ok() =>
        (await CheckSecrets_Modes.staged(root, search, ~environment))->Result.map(() =>
          "the tracked files and the staged changes"
        )
      }
    | Commits(range) =>
      (await CheckSecrets_Modes.commits(root, range, search, ~environment))->Result.map(count =>
        `the ${count->Int.toString} commit${count == 1 ? "" : "s"} of ${range}`
      )
    }

  // The answer for a worktree, once its top and its main worktree are known.
  let answerIn = async (worktrees: CheckSecrets_Worktrees.t, ~mode, ~environment) =>
    switch worktrees->filesOf(~environment) {
    | Error(reason) => CouldNotLook(reason)
    | Ok(found) if found->Array.every(({paths}) => paths == []) =>
      NothingLookedFor(
        CheckSecrets_Files.noneIn(
          worktrees.root,
          ~main=?worktrees.main->Option.map(({root}) => root),
        ),
      )
    | Ok(found) =>
      let files = found->CheckSecrets_Files.named
      switch found->valuesIn->Result.map(CheckSecrets_Values.lookedFor) {
      | Error(answer) => answer
      | Ok([]) =>
        NothingLookedFor(
          `there is no value of ${CheckSecrets_Values.shortest->Int.toString} characters or more in ${files}`,
        )
      | Ok(values) =>
        let search = CheckSecrets_Searcher.make(values)
        switch await mode->look(~root=worktrees.root, ~search, ~environment) {
        | Error(reason) => CouldNotLook(reason)
        | Ok(what) => search.hit() ? Yes({files, what}) : No({files, what})
        }
      }
    }
)

// The answer to these arguments, in the repository of this working directory, with git
// run in this environment (CheckSecrets_Git: None is that of the check's own process).
let answer = async (~cwd, ~arguments, ~environment) =>
  switch arguments->CheckSecrets_Arguments.parse {
  | None => Usage
  | Some(mode) =>
    switch cwd->CheckSecrets_Worktrees.find(~environment) {
    | Error(reason) => CouldNotLook(reason)
    | Ok(worktrees) => await worktrees->answerIn(~mode, ~environment)
    }
  }

// Prints the answer, and gives the status the process ends with. git runs with the
// environment of the process.
let main = async (~cwd, ~arguments) => {
  let answer = await answer(~cwd, ~arguments, ~environment=None)
  answer->print
  answer->status
}
