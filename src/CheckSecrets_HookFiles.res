// The hook files of a project, as texts: the block that `check-secrets install-hooks`
// writes into a pre-commit and a pre-push hook, the file it makes where there is none,
// and where the block goes in a file that is there. Nothing here reads or writes a file
// (CheckSecrets_InstallHooks does); a text goes in and a text comes out.
//
// A hook file is a frame and its steps. The frame sets `status=0` at its top and ends
// with `exit "${status}"`; each step is a block between two marker lines, and a step
// that refuses sets `status=1`, so that one attempt shows every refusal. The block of
// check-secrets is one such step. It finds the package (the hook has to, before it can
// run anything of it) and runs the package's command for hooks, bin/check-secrets-hook,
// which does the rest and whose header says what that is.
//
// The block is written for the shell of the frame, bash, and uses nothing a POSIX shell
// does not have.

// The two hooks: the staged changes before a commit, the commits before a push.
type hook =
  | PreCommit
  | PrePush

let hooks = [PreCommit, PrePush]

// The name of the hook's file in the folder of hooks.
let name = hook =>
  switch hook {
  | PreCommit => "pre-commit"
  | PrePush => "pre-push"
  }

// What the project knows and the package does not: the folder of its package.json below
// the top of the repository, where its node_modules is ("" at the top itself), and what
// a person runs there for the project's node ("" when nothing says) and for its packages.
type project = {folder: string, node: string, install: string}

// The two marker lines of the block. What is between them is the installer's, and is
// replaced by its next run; the lines themselves, and all that is outside them, are the
// project's.
let first = "# >>> check-secrets >>>"
let last = "# <<< check-secrets <<<"

// The last line of a frame, as the installer writes it, and as a file that is there may
// have it.
let ends = `exit "\${status}"`

%%private(
  let endings = [ends, `exit "$status"`, "exit ${status}", "exit $status"]

  // A text as one word of the shell, whatever is in it.
  let quoted = text => "'" ++ text->String.replaceAll("'", "'\\''") ++ "'"

  // What is refused, in the words of the messages.
  let action = hook =>
    switch hook {
    | PreCommit => "commit"
    | PrePush => "push"
    }

  let written = [
    "# Written by `check-secrets install-hooks` (@greenfinity/check-secrets), and",
    "# written again by its next run: change nothing between the two marker lines",
    "# by hand. `check-secrets install-hooks --check` says whether this is the",
    "# block of the installed version.",
    "#",
  ]

  let does = hook =>
    switch hook {
    | PreCommit => [
        "# Refuses the commit when a value of a git-ignored env file is in the staged",
        "# changes, and when the check could not look. A step that writes the index",
        "# (a formatter) stands before this one: what is checked is the index as the",
        "# commit takes it. What a \"yes\" means, and that an agent stops there and",
        "# never uses --no-verify, is in the lines the step prints and in the README",
        "# of the package, \"Hooks\".",
        "#",
      ]
    | PrePush => [
        "# Refuses the push when a value of a git-ignored env file is in the commits",
        "# it would publish (their changes and their messages), and when the check",
        "# could not look. It reads the commits however they were made, so it reads",
        "# what git runs no pre-commit hook for: the commits of a rebase, a",
        "# cherry-pick, a merge, a commit made with --no-verify. One thing it does",
        "# not find in them: a value written into an env file that is committed and",
        "# that no rule ignores, which check-secrets takes for published once it is",
        "# committed; only the pre-commit step stops that. Which commits are read for",
        "# a new branch, a force push, a tag and a deleted ref, and what else is not",
        "# seen, is in the README of the package, \"Hooks\".",
        "#",
        "# The lines git gives for the refs of the push are the frame's: it reads",
        "# them once, before the steps, into `refs`, with their number in",
        "# `ref_count`. This step reads no standard input itself, which a step",
        "# before it may have read to its end, and refuses a push whose lines were",
        "# not read that way.",
        "#",
      ]
    }

  let values = ({folder, node, install}) => [
    "# The project's values: the folder of its package.json below the top of the",
    "# repository (empty: the top itself), and what a person runs there for the",
    "# project's node and for its packages.",
    `check_secrets_folder=${folder->quoted}`,
    `check_secrets_node=${node->quoted}`,
    `check_secrets_install=${install->quoted}`,
  ]

  let found = hook => [
    "# The command is looked for here and not by the package: a hook has to find",
    "# the package before it can run anything of it. In this worktree's own",
    "# node_modules first; a linked worktree that has no such command there (no",
    "# packages installed, or a version from before it) uses the main worktree's,",
    `# and says which of the two it is. With neither, the ${hook->action} is refused.`,
    "check_secrets_below=\"${check_secrets_folder:+/${check_secrets_folder}}\"",
    "check_secrets_command='node_modules/.bin/check-secrets-hook'",
    "check_secrets_top=\"$(git rev-parse --show-toplevel 2> /dev/null)\"",
    "check_secrets_main=\"$(git worktree list --porcelain 2> /dev/null | sed -n '1s/^worktree //p')\"",
    "if [ \"${check_secrets_main}\" = \"${check_secrets_top}\" ]; then check_secrets_main=''; fi",
    "check_secrets_hook=''",
    "if [ -n \"${check_secrets_top}\" ] && [ -f \"${check_secrets_top}${check_secrets_below}/${check_secrets_command}\" ]; then",
    "  check_secrets_hook=\"${check_secrets_top}${check_secrets_below}/${check_secrets_command}\"",
    "elif [ -n \"${check_secrets_main}\" ] && [ -f \"${check_secrets_main}${check_secrets_below}/${check_secrets_command}\" ]; then",
    "  check_secrets_hook=\"${check_secrets_main}${check_secrets_below}/${check_secrets_command}\"",
    "  if [ -n \"${check_secrets_top}\" ] && [ -e \"${check_secrets_top}${check_secrets_below}/node_modules/.bin/check-secrets\" ]; then",
    "    echo \"check-secrets-hook: this worktree's check-secrets is a version from before the command for hooks: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)\" >&2",
    "  else",
    "    echo \"check-secrets-hook: this worktree has no check-secrets installed: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)\" >&2",
    "  fi",
    "fi",
    "check_secrets_where=\"${check_secrets_folder:+ in ${check_secrets_folder}/}\"",
    "check_secrets_first=\"${check_secrets_node:+${check_secrets_node} && }\"",
    "check_secrets_named=\"${check_secrets_node:+\\`${check_secrets_node}\\`, }\"",
  ]

  // The status the block asks the command for as its "no" (--no-as): the one the check's
  // own process has for it.
  let no = "21"

  // The lines of the block that run the command, when it was found, and take its
  // answer. A "no" is the status that was asked for, and nothing else is: 0 is what a
  // file that did nothing ends with as well.
  let runs = hook => {
    let options = `--in "\${check_secrets_folder}" --node-hint "\${check_secrets_node}" --install-hint "\${check_secrets_install}" --no-as ${no}`
    [
      "  # A \"no\" is the status asked for with --no-as, which only the command, run",
      "  # to its end, gives. 0 is no answer: an empty file in the place of the",
      "  # command ends with it, and so does a copy of it that was cut off.",
      "  check_secrets_answer=0",
      switch hook {
      | PreCommit => `  "\${check_secrets_hook}" ${options} --staged || check_secrets_answer=$?`
      | PrePush =>
        `  printf '%s' "\${refs-}" | "\${check_secrets_hook}" ${options} --pushed "\${1:-}" "\${2:-}" "\${ref_count}" || check_secrets_answer=$?`
      },
      "  case \"${check_secrets_answer}\" in",
      `    ${no}) ;;`,
      "    1 | 2) status=1 ;;",
      "    *) check_secrets_reason=\"${check_secrets_hook} ended with ${check_secrets_answer}, which is no answer of the command for hooks: the file is not that command, or not all of it (an install that is not whole). Run \\`${check_secrets_first}${check_secrets_install}\\`${check_secrets_where}.\" ;;",
      "  esac",
    ]
  }

  // The lines of the block for a command that is in neither place.
  let missing = [
    "  check_secrets_there=\"${check_secrets_main:+, nor in ${check_secrets_main}${check_secrets_below} (the main worktree)}\"",
    "  check_secrets_reason=\"check-secrets is not installed: there is no ${check_secrets_command} in ${check_secrets_top:-a worktree that git does not name}${check_secrets_below}${check_secrets_there}. Run \\`${check_secrets_first}${check_secrets_install}\\`${check_secrets_where}.\"",
  ]

  // The lines of the block that refuse when there was no answer of the command, in the
  // words the command itself has for a check that did not answer.
  let refuses = hook => {
    let action = hook->action
    [
      "if [ -n \"${check_secrets_reason}\" ]; then",
      "  printf '%s\\n' \\",
      "    \"check-secrets-hook: ${check_secrets_reason}\" \\",
      `    "check-secrets-hook: the ${action} is refused: check-secrets did not answer (the reason is above). A ${action} goes through only when the check ran and said \\"no\\"." \\`,
      "    \"  - Where the reason says what to run (${check_secrets_named}\\`${check_secrets_install}\\`${check_secrets_where}), run it and try again.\" \\",
      "    \"  - Otherwise an agent stops and reports the reason. It does not use --no-verify here either.\" >&2",
      "  status=1",
      "fi",
    ]
  }

  let decides = hook =>
    ["check_secrets_reason=''"]
    ->Array.concat(
      switch hook {
      | PreCommit => ["if [ -n \"${check_secrets_hook}\" ]; then"]
      | PrePush => [
          "if [ \"${ref_count+read}\" != 'read' ]; then",
          "  echo \"check-secrets-hook: the push is refused: the lines git gives for the refs of the push were not read before this step. The hook reads them once, into \\`refs\\` and \\`ref_count\\`, before its steps (the README of @greenfinity/check-secrets, \\\"Hooks\\\").\" >&2",
          "  status=1",
          "elif [ -n \"${check_secrets_hook}\" ]; then",
        ]
      },
    )
    ->Array.concat(hook->runs)
    ->Array.concat(["else"])
    ->Array.concat(missing)
    ->Array.concat(["fi"])
    ->Array.concat(hook->refuses)
)

// The lines of the block for this hook of this project, between the two marker lines and
// without them.
let block = (hook, project) =>
  written
  ->Array.concat(hook->does)
  ->Array.concat(project->values)
  ->Array.concat(hook->found)
  ->Array.concat(hook->decides)

// The lines of the frame that read what git gives a pre-push hook on its standard
// input, once, for every step. A pre-push file that is there gets the block only when it
// has these lines as they stand, right after its `status=0`: the block refuses a push
// whose lines were not read, and a standard input can be read once.
//
// `read` ends with 1 at the end of the lines and with 1 when it could not read (a
// standard input that is a folder, say): the status does not tell the two apart, in bash
// 3.2 or in a later one. What `read` says of a failure is the one sign of it. So the
// lines are read where that can be taken down without a file, in a process
// substitution, and three things come back from there, a NUL after each: what was said,
// the lines, their number. Something said, or no number: the push is refused.
let reads = [
  `refs=""`,
  `ref_count=""`,
  `ref_said=""`,
  "if { exec 3<&0; } 2> /dev/null; then",
  "  # `read` ends with 1 at the end of the lines and with 1 when it could not",
  "  # read, so what it says of a failure is the one sign of it. The lines are",
  "  # read where that can be taken down, and three things come back, a NUL",
  "  # after each: what was said, the lines, their number.",
  "  {",
  "    IFS= read -r -d '' ref_said",
  "    IFS= read -r -d '' refs",
  "    IFS= read -r -d '' ref_count",
  "  } < <(",
  "    {",
  "      ref_count=0",
  `      while IFS= read -r ref_line <&3 || [ -n "\${ref_line}" ]; do`,
  `        [ -n "\${ref_line}" ] || continue`,
  `        refs="\${refs}\${ref_line}`,
  `"`,
  "        ref_count=$((ref_count + 1))",
  "      done",
  `      printf '\\0%s\\0%s\\0' "\${refs}" "\${ref_count}" >&2`,
  "    } 2>&1",
  "  )",
  "  exec 3<&-",
  `  if [ -n "\${ref_said}" ]; then`,
  `    printf '%s' "\${ref_said}" >&2`,
  `    ref_count=""`,
  "  fi",
  `  case "\${ref_count}" in`,
  "    '' | *[!0-9]*)",
  `      echo "pre-push: the lines git gives for the refs of the push could not be read (the standard input gave an error, or nothing came back of the reading): the push is refused" >&2`,
  "      status=1",
  `      refs=""`,
  "      ref_count=0",
  "      ;;",
  "  esac",
  "else",
  `  echo "pre-push: the lines git gives for the refs of the push could not be read (no standard input): the push is refused" >&2`,
  "  status=1",
  "  ref_count=0",
  "fi",
]

%%private(
  let frame = hook =>
    switch hook {
    | PreCommit => [
        "#!/usr/bin/env bash",
        "",
        "# Pre-commit hook: the steps below run in the order written, each in a block",
        "# of its own between its two marker lines. A step that refuses the commit",
        "# sets status=1 and the hook goes on, so one attempt shows every refusal; the",
        "# hook's last line exits with the status.",
        "#",
        "# Adding a step: a new block before the last line, with nothing shared with",
        "# the other blocks except `status`. No `exec` and no `exit` inside a block:",
        "# either would skip the steps after it.",
        "",
        "status=0",
        "",
      ]
    | PrePush =>
      [
        "#!/usr/bin/env bash",
        "",
        "# Pre-push hook: the steps below run in the order written, each in a block",
        "# of its own between its two marker lines. A step that refuses the push sets",
        "# status=1 and the hook goes on; the hook's last line exits with the status.",
        "#",
        "# git gives the hook the remote's name and URL as arguments, and one line",
        "# for each ref of the push on the standard input: <local ref> <local name>",
        "# <remote ref> <remote name>. The lines are read once, into `refs`, with",
        "# their number in `ref_count`, and a step that needs them gets them on its",
        "# own standard input. They are read with the shell's own `read`: no command",
        "# and no temporary file whose failure would look like a push without refs.",
        "# A standard input that is not there, or that cannot be read, is not \"no",
        "# refs\": the push is refused.",
        "#",
        "# Adding a step: a new block before the last line, with nothing shared with",
        "# the other blocks except `status`, `refs` and `ref_count`. No `exec` and no",
        "# `exit` inside a block: either would skip the steps after it.",
        "",
        "status=0",
      ]
      ->Array.concat(reads)
      ->Array.concat([""])
    }

  let text = lines => lines->Array.join("\n") ++ "\n"

  let marked = (hook, project) => [first]->Array.concat(block(hook, project))->Array.concat([last])
)

// The file the installer makes where there is none: the frame, and the block as its one
// step.
let whole = (hook, project) =>
  hook
  ->frame
  ->Array.concat(marked(hook, project))
  ->Array.concat(["", ends])
  ->text

// What becomes of a hook file.
type placed =
  // There was no file: this is its text.
  | Created(string)
  // The block was not in the file, and is in this text, before the frame's last line.
  | Added(string)
  // The block was in the file, another one than this version writes for this project:
  // in this text it is replaced, and nothing else is.
  | Replaced(string)
  // The block is in the file as this version writes it, where the hook reaches it.
  | Unchanged
  // The file has no block and is of another shape than the frame: where the block goes
  // in it is not guessed at. Why.
  | ByHand(string)
  // The file has the block, in a place or in a frame where the text does not tell that
  // the hook reaches it and exits with its status. Why.
  | Unsound(string)

// What a hook file with the block must be, for the block to do its work, and what a file
// without it must be, for the block to be put into it. The text has to show it: where it
// cannot be told, the answer is that it is not so.
//
//   - one line `status=0`, with nothing above it but comments and empty lines, and above
//     the block;
//   - the last line that is not empty is `exit "${status}"` (or the same without the
//     quotes or the braces), below the block;
//   - in pre-push, the lines that read the refs of the push (`reads`) as they stand,
//     right below `status=0` and above the block;
//   - outside the block and those lines, no line that is not a comment has a word that
//     can end the hook or hand it over before its last line (exit, exec, return, eval,
//     source or `.`, trap, kill), a here-document (which can take the lines below it for
//     its text), anything that sets `status` but `status=1`, or, in pre-push, anything
//     that sets `refs` or `ref_count`. The words are looked for wherever they stand in
//     such a line, in a string too: what they do there is not read;
//   - the line above the block does not end with a backslash;
//   - bash reads what stands above the block as whole commands, and what stands above
//     the last line too (`parses`: bash -n). So neither is inside something that was
//     opened above it and is closed below: an `if`, a function, a quote.
//
// What this does not see: a command that ends the hook by another name (a script of the
// project that kills its parent), and what a step does to the hook's own state by means
// that are no words of the list.
%%private(
  // The places of a line among these lines.
  let placesOf = (lines, line) =>
    lines->Array.reduceWithIndex([], (places, found, index) =>
      found == line ? places->Array.concat([index]) : places
    )

  // Whether these lines stand in those, one after the other, from this place on.
  let standAt = (lines, these, place) =>
    these->Array.everyWithIndex((line, index) => lines->Array.get(place + index) == Some(line))

  // A line that does nothing: an empty one, or a comment.
  let silent = line => {
    let line = line->String.trim
    line == "" || line->String.startsWith("#")
  }

  // The place of the frame's last line: the last line of the file that is not empty,
  // when it is one of the forms of that line.
  let placeOfExit = lines =>
    switch lines->Array.findLastIndex(line => line->String.trim != "") {
    | -1 => None
    | place =>
      lines
      ->Array.get(place)
      ->Option.flatMap(line => endings->Array.includes(line) ? Some(place) : None)
    }

  let shape = `it is not of the shape the block is put into: one line \`status=0\` at its top, with nothing but comments above it, and \`${ends}\` as its last line`

  // A word that can end the hook or hand it over, as a word of its own.
  let ending = /(^|[^A-Za-z0-9_.\/-])(exit|exec|return|eval|source|trap|kill)($|[^A-Za-z0-9_.\/-])/
  let sourcing = /(^|[;&|({])\s*\.\s+\S/
  let settingStatus = /(^|[^A-Za-z0-9_])status\s*\+?=|(^|[^A-Za-z0-9_])(unset|read|local|declare|typeset|readonly|export|let)\s[^;&|]*status($|[^A-Za-z0-9_])/
  let statusToOne = /(^|[^A-Za-z0-9_])status=1(?![A-Za-z0-9_"'$\\{])/g
  let settingRefs = /(^|[^A-Za-z0-9_])(refs|ref_count)\s*\+?=|(^|[^A-Za-z0-9_])(unset|read|local|declare|typeset|readonly|export|let)\s[^;&|]*(refs|ref_count)($|[^A-Za-z0-9_])/

  // Why a line outside the block cannot stand in a hook file with the block: None when
  // nothing in it says so.
  let wrongIn = (line, hook) =>
    if ending->RegExp.test(line) || sourcing->RegExp.test(line) {
      Some(
        "has a word that can end the hook, or hand it over, before its last line (exit, exec, return, eval, source, trap, kill): whether the block is reached, and the hook exits with its status, is not guessed at",
      )
    } else if line->String.includes("<<") {
      Some("has a here-document, which can take the lines below it for its text")
    } else if settingStatus->RegExp.test(line->String.replaceRegExp(statusToOne, "$1")) {
      Some("sets `status` otherwise than to 1: the status of the block could be lost")
    } else if hook == PrePush && settingRefs->RegExp.test(line) {
      Some("sets `refs` or `ref_count`, which the frame read for the block")
    } else {
      None
    }

  // Whether the hook file of these lines is one in which a block that stands from
  // `from` to `to_` (to_ < from: it is not there yet, and goes before the line at
  // `from`) is reached and has its status kept: Ok, or why not.
  let framed = (lines, hook, ~from, ~to_, ~parses) => {
    let above = lines->Array.slice(~start=0, ~end=from)
    switch (lines->placesOf("status=0"), lines->placeOfExit) {
    | ([status], Some(exit))
      if status < from &&
      exit > to_ &&
      exit >= from &&
      above
      ->Array.slice(~start=0, ~end=status)
      ->Array.every(silent) =>
      // The lines that read the refs of the push: the first lines below `status=0` that
      // are no comments.
      let reading = switch hook {
      | PreCommit => Some((0, -1))
      | PrePush =>
        let place =
          lines->Array.findIndexWithIndex((line, index) => index > status && !(line->silent))
        place >= 0 && lines->standAt(reads, place) && place + reads->Array.length <= from
          ? Some((place, place + reads->Array.length - 1))
          : None
      }
      switch reading {
      | None =>
        Error(
          "it does not read the lines git gives for the refs of the push as the block needs them: once, right below `status=0` and above the block, into `refs` and `ref_count`, with the lines this version writes for it",
        )
      | Some((readFrom, readTo)) =>
        let wrong =
          lines
          ->Array.mapWithIndex((line, index) =>
            line->silent ||
            index == status ||
            index == exit ||
            index >= from && index <= to_ ||
            (index >= readFrom && index <= readTo)
              ? None
              : line
                ->wrongIn(hook)
                ->Option.map(why => `line ${(index + 1)->Int.toString} ${why}`)
          )
          ->Array.findMap(found => found)
        let continued =
          above
          ->Array.findLast(line => !(line->silent))
          ->Option.mapOr(false, line => line->String.trimEnd->String.endsWith("\\"))
        switch wrong {
        | Some(why) => Error(why)
        | None if continued =>
          Error("the line above the block ends with a backslash, which joins the next line to it")
        | None
          if !(above->text->parses) || !(lines->Array.slice(~start=0, ~end=exit)->text->parses) =>
          Error(
            "bash does not read what stands above the block, or above the last line, as whole commands (`bash -n`): the block or the last line would be inside something that is opened above it (an `if`, a function, a quote), or bash could not be asked",
          )
        | None => Ok()
        }
      }
    | _ => Error(shape)
    }
  }

  // The block put into a file that has none: before the frame's last line, with an empty
  // line on either side of it.
  let added = (lines, hook, project, ~before) => {
    let above = lines->Array.slice(~start=0, ~end=before)
    let spaced = switch above->Array.at(-1) {
    | Some("") | None => above
    | Some(_) => above->Array.concat([""])
    }
    spaced
    ->Array.concat(marked(hook, project))
    ->Array.concat([""])
    ->Array.concat(lines->Array.slice(~start=before))
    ->Array.join("\n")
  }
)

// What becomes of the hook file of this text, None where there is no file, for this hook
// of this project. A file is changed between the two marker lines or, when it has
// neither of them, by the block put before its last line; never anywhere else. And only
// a file in which the block does its work, as far as its text tells (the conditions are
// above `framed`): any other is left as it is. `parses` says whether bash reads a text as
// whole commands, without running any.
let place = (file, hook, project, ~parses) =>
  switch file {
  | None => Created(whole(hook, project))
  | Some(file) =>
    let lines = file->String.split("\n")
    switch (lines->placesOf(first), lines->placesOf(last)) {
    | ([from], [to_]) if from < to_ =>
      switch lines->framed(hook, ~from, ~to_, ~parses) {
      | Error(reason) => Unsound(reason)
      | Ok() =>
        let between = lines->Array.slice(~start=from + 1, ~end=to_)
        let block = block(hook, project)
        between == block
          ? Unchanged
          : Replaced(
              lines
              ->Array.slice(~start=0, ~end=from + 1)
              ->Array.concat(block)
              ->Array.concat(lines->Array.slice(~start=to_))
              ->Array.join("\n"),
            )
      }
    | ([], []) =>
      switch lines->placeOfExit {
      | None => ByHand(shape)
      | Some(exit) =>
        switch lines->framed(hook, ~from=exit, ~to_=exit - 1, ~parses) {
        | Error(reason) => ByHand(reason)
        | Ok() => Added(lines->added(hook, project, ~before=exit))
        }
      }
    | _ =>
      ByHand(`its marker lines are not one pair, \`${first}\` and after it \`${last}\`, each once`)
    }
  }

// Whether the hook file of this text has the block this version writes for this hook of
// this project, where the hook reaches it.
type matched =
  | Matches
  // It has the block, and another one.
  | Differs
  // It has the block, where the text does not tell that the hook reaches it and exits
  // with its status. Why.
  | NotReached(string)
  // It has no block, or marker lines that are no pair.
  | NoBlock

let matches = (file, hook, project, ~parses) =>
  switch file->Some->place(hook, project, ~parses) {
  | Unchanged => Matches
  | Replaced(_) => Differs
  | Unsound(reason) => NotReached(reason)
  | Created(_) | Added(_) | ByHand(_) => NoBlock
  }
