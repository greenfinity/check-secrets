// Is a secret of the env files in what is about to be committed?
//
//   check-secrets                 the staged changes (run it before every commit)
//   check-secrets --tree          every tracked file as it is on disk, and the staged changes
//   check-secrets --commits A..B  the changes and messages of these commits, e.g. main..HEAD
//
// (`check-secrets install-hooks` is another command behind the same name: it writes the
// hook files of a project, which run the check before a commit and a push. `main` hands
// it on to CheckSecrets_InstallHooks; nothing else here is about it.)
//
// Which env files hold the secrets, and how much of each, is the rule of one module,
// CheckSecrets_Files, and is said there only: those of the worktree, in whatever folder,
// for what is not committed on purpose. CheckSecrets_Listing asks git for them and reads
// them. In a linked worktree, which has none, the env files of the main worktree are read
// as well (CheckSecrets_Worktrees). It looks for the value of every variable of each, whatever
// its name, 8 characters or longer, in the repository of the working directory. The env
// files are read only to know what must not get out. How a file's values are read, by
// Node's parser and as the shell cuts them, is in CheckSecrets_Values.
//
// A key that is only exported in the shell is in no file, and is not looked for.
//
// It prints "yes" or "no", never a value or the line that holds one. Below a "yes" it
// says which value is meant, by the env file and the variable that has it, and where it
// is: the tracked file and the line, or the commit (CheckSecrets_Report). The first line
// and the status are the answer; those lines are made after the first line is printed,
// of a second look, and change nothing of it.
//
// What it cannot find: a value that is not there as it stands in the file, byte for byte:
// one split across lines, or encoded (base64, URL-encoded, escaped, compressed). A "no" is
// about the plain value only.
//
//   exit 0  "no": the values were looked for and none is there; or there is no such env
//           file, or no value in any, and it says that nothing was looked for
//   exit 1  "yes": a value is there
//   exit 2  it could not look: git failed (a wrong range, not a repository), a file could
//           not be read, an env file is no UTF-8 text, the top of the working tree or the
//           main worktree of a linked one was not found, the arguments are wrong. Never
//           reported as "no".
//
// These are the statuses of the command, bin/check-secrets.mjs. It runs the compiled
// entry point in a process of its own. The entry point's own statuses for "no" and "yes"
// are others (`no` and `yes` below), and the command answers "could not look" itself,
// with exit 2, when the entry point ended with any status that is no answer: node could
// not load it, something was thrown, nothing ran. The modules: the arguments
// (CheckSecrets_Arguments), where it looks (CheckSecrets_Worktrees), which files
// (CheckSecrets_Files, CheckSecrets_Listing), their values (CheckSecrets_Values), the search
// (CheckSecrets_Searcher), the searches of what git shows as changes and of the commits
// as they are stored (CheckSecrets_Diff, CheckSecrets_Stored), git (CheckSecrets_Git), the
// three things looked at (CheckSecrets_Modes), where a value is and how a "yes" tells it
// (CheckSecrets_Places, CheckSecrets_Report), and the entry point (CheckSecrets_Main),
// which only calls `main` here.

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

// The first line the check prints, the only one of every answer but "yes". It holds no
// value of an env file.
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

  // No line below the first: of every answer but "yes".
  let nothingToTell = async () => []

  // The env files that are read, with their values: of the worktree the check runs in,
  // and of the main worktree when that is another. Both are read before anything is
  // answered: what could not be listed or read is no "no".
  let readOf = ({root, environment, main}: CheckSecrets_Worktrees.t) =>
    switch (root->CheckSecrets_Listing.readIn(~environment), main) {
    | (Error(reason), _) => Error(reason)
    | (Ok(here), None) => Ok([(root, false, here)])
    | (Ok(here), Some({root: mainRoot, environment})) =>
      switch mainRoot->CheckSecrets_Listing.readIn(~environment) {
      | Ok(main) => Ok([(root, false, here), (mainRoot, true, main)])
      | Error(reason) => Error(`in the main worktree ${mainRoot}: ${reason}`)
      }
    }

  // Looks at what the mode names, and says what that was. git is run in the top folder,
  // in the environment that names the repository from there (CheckSecrets_Worktrees).
  let look = async (mode: CheckSecrets_Arguments.t, ~root, ~searches, ~environment) =>
    switch mode {
    | Staged =>
      (await CheckSecrets_Modes.staged(root, searches, ~environment))->Result.map(() =>
        "the staged changes"
      )
    | Tree =>
      switch CheckSecrets_Modes.tree(root, searches.whole, ~environment) {
      | Error(reason) => Error(reason)
      | Ok() =>
        (await CheckSecrets_Modes.staged(root, searches, ~environment))->Result.map(() =>
          "the tracked files and the staged changes"
        )
      }
    | Commits(range) =>
      (await CheckSecrets_Modes.commits(root, range, searches, ~environment))->Result.map(count =>
        `the ${count->Int.toString} commit${count == 1 ? "" : "s"} of ${range}`
      )
    }

  // The env files that were read as the lines below a "yes" name them, each with its
  // values to look for and what tells them: those of the file on disk, and those of its
  // staged version.
  let namedOf = read =>
    read->Array.flatMap(((_, ofMain, read)) =>
      read->Array.map(({name, named, staged}: CheckSecrets_Listing.read) => (
        ofMain ? `${name} of the main worktree` : name,
        named,
        staged,
      ))
    )

  // The answer for a worktree, once its top and its main worktree are known; and what
  // makes the lines that tell a "yes", when it is called.
  let answerIn = async (worktrees: CheckSecrets_Worktrees.t, ~mode) =>
    switch worktrees->readOf {
    | Error(reason) => (CouldNotLook(reason), nothingToTell)
    | Ok(read) if read->Array.every(((_, _, read)) => read == []) => (
        NothingLookedFor(
          CheckSecrets_Files.noneIn(
            worktrees.root,
            ~main=?worktrees.main->Option.map(({root}) => root),
          ),
        ),
        nothingToTell,
      )
    | Ok(read) =>
      let files =
        read
        ->Array.map(((root, ofMain, read)): CheckSecrets_Files.found => {
          root,
          paths: read->Array.map(({name}) => name),
          ofMain,
        })
        ->CheckSecrets_Files.named
      switch read
      ->Array.flatMap(((_, _, read)) => read->Array.flatMap(({values}) => values))
      ->CheckSecrets_Values.lookedFor {
      | [] =>
        // The values that were left out as published are no values to look for: when they
        // were all there was, the reason says so.
        let published =
          read
          ->Array.flatMap(((_, _, read)) => read->Array.flatMap(({published}) => published))
          ->CheckSecrets_Values.lookedFor
        (
          NothingLookedFor(
            `there is no value of ${CheckSecrets_Values.shortest->Int.toString} characters or more in ${files}${published == []
                ? ""
                : " that is not committed in an env file"}`,
          ),
          nothingToTell,
        )
      | values =>
        let searches = CheckSecrets_Diff.searches(values)
        let environment = worktrees.environment
        switch await mode->look(~root=worktrees.root, ~searches, ~environment) {
        | Error(reason) => (CouldNotLook(reason), nothingToTell)
        // The answer is given here. What tells it is made after it, of a second look.
        | Ok(what) if searches->CheckSecrets_Diff.hit => (
            Yes({files, what}),
            () =>
              read
              ->namedOf
              ->CheckSecrets_Report.told(
                ~mode,
                ~root=worktrees.root,
                ~environment,
                ~first=searches->CheckSecrets_Diff.found,
              ),
          )
        | Ok(what) => (No({files, what}), nothingToTell)
        }
      }
    }
)

// The answer to these arguments, in the repository of this working directory, with git
// run in this environment (CheckSecrets_Git: None is that of the check's own process);
// and what makes the lines that tell a "yes" below its first line, when it is called:
// none for any other answer. The answer does not wait for those lines, and is not
// changed by them.
let answered = async (~cwd, ~arguments, ~environment) =>
  switch arguments->CheckSecrets_Arguments.parse {
  | None => (Usage, nothingToTell)
  | Some(mode) =>
    switch cwd->CheckSecrets_Worktrees.find(~environment) {
    | Error(reason) => (CouldNotLook(reason), nothingToTell)
    | Ok(worktrees) => await worktrees->answerIn(~mode)
    }
  }

// The answer alone.
let answer = async (~cwd, ~arguments, ~environment) => {
  let (answer, _) = await answered(~cwd, ~arguments, ~environment)
  answer
}

%%private(let process = NodeJsGaps.Process.process)

// From here on the process ends with this status, that of the answer, in two cases in
// which it would end with another: when something is thrown that nothing catches, and
// when it has nothing left to do before `main` came to its end. Nothing of what tells a
// "yes" changes the status. An output that was closed, by a reader that took the first
// line or none, is the first case: what the process is told of it is an error nobody
// takes, which is thrown. A signal that ends the process is none of this: a check that
// was killed has not answered (bin/check-secrets.mjs says so).
let endAs = status => {
  process->NodeJsGaps.Process.setExitCode(status)
  process
  ->NodeJs.Process.onUncaughtException((_, _) => process->NodeJs.Process.exitWithCode(status))
  ->ignore
}

%%private(
  // Prints the answer, then the lines that tell a "yes", and gives the status of the
  // answer, whatever became of those lines.
  let check = async (~cwd, ~arguments) => {
    let (answer, tell) = await answered(~cwd, ~arguments, ~environment=None)
    switch answer {
    | Yes(_) => endAs(answer->status)
    | No(_) | NothingLookedFor(_) | CouldNotLook(_) | Usage => ()
    }
    answer->print
    try {
      switch await tell() {
      | [] => ()
      | told => Console.log(told->Array.join("\n"))
      }
    } catch {
    | _ => ()
    }
    answer->status
  }

  // check-secrets install-hooks: another command behind the same name
  // (CheckSecrets_InstallHooks). It prints its lines, one for each hook file, and gives
  // a status the command knows: that of a "no", which the command exits with 0 for, when
  // the hooks are in place; that of a "yes", exit 1, when one is not; and 2 when nothing
  // was done, with the reason or the usage on the standard error.
  let installHooks = (~cwd, ~arguments) => {
    let (outcome, lines) = CheckSecrets_InstallHooks.run(~cwd, ~arguments, ~environment=None)
    lines->Array.forEach(line => Console.log(line))
    switch outcome {
    | InPlace => no
    | NotInPlace => yes
    | CouldNot(reason) =>
      Console.error(reason->CheckSecrets_InstallHooks.said)
      2
    | Usage =>
      Console.error(CheckSecrets_Arguments.usage)
      2
    }
  }
)

// Does what the arguments ask for and gives the status the process ends with. Of the
// check: that of the answer, whatever became of the lines that tell a "yes", as long as
// the process is not ended from outside. git runs with the environment of the process.
let main = async (~cwd, ~arguments) =>
  switch arguments->Array.get(0) {
  | Some("install-hooks") => installHooks(~cwd, ~arguments=arguments->Array.slice(~start=1))
  | _ => await check(~cwd, ~arguments)
  }
