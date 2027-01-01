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
// which does the rest and whose header says what that is. In pre-push the installer has
// a second block, the first step of the hook: it reads the lines git gives the hook,
// once, for every step below it. Both are the installer's to write again.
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

// The two marker lines of the block of pre-push that reads the lines of the push.
let firstOfReading = "# >>> check-secrets, the lines of the push >>>"
let lastOfReading = "# <<< check-secrets, the lines of the push <<<"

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
        "# The lines git gives for the refs of the push are read once, by the block",
        "# at the top of the hook, into `refs`, with their number in `ref_count`.",
        "# This step reads no standard input itself, and refuses a push whose lines",
        "# were not read that way.",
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
          "  echo \"check-secrets-hook: the push is refused: the lines git gives for the refs of the push were not read before this step. The block that reads them, into \\`refs\\` and \\`ref_count\\`, is not above it: \\`check-secrets install-hooks\\` puts it there (the README of @greenfinity/check-secrets, \\\"Hooks\\\").\" >&2",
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

// The lines of the block of pre-push that reads what git gives the hook on its standard
// input, once, for every step of the hook, between its two marker lines and without
// them. It is the first step, right below `status=0`: a standard input is read once.
//
// `read` ends with 1 at the end of the lines and with 1 when it could not read (a
// standard input that is a folder, say): the status does not tell the two apart, in bash
// 3.2 or in a later one. What `read` says of a failure is the one sign of it. So the
// lines are read where that can be taken down without a file, in a process
// substitution, and three things come back from there, a NUL after each: what was said,
// the lines, their number. Something said, or no number: the push is refused, and what
// was said is shown. A trace of the shell (set -x, SHELLOPTS=xtrace) would be written
// there too, and taken for an error: it is turned off for the reading.
let reading = [
  "# Written by `check-secrets install-hooks` (@greenfinity/check-secrets), and",
  "# written again by its next run: change nothing between the two marker lines",
  "# by hand.",
  "#",
  "# Reads the lines git gives for the refs of the push, once, into `refs`, with",
  "# their number in `ref_count`, for the steps below: a step takes them from",
  "# there (`printf '%s' \"${refs}\" | a-step`) and sets neither. It is the first",
  "# step of the hook, since a standard input can be read once.",
  "#",
  "# `read` ends with 1 at the end of the lines and with 1 when it could not",
  "# read, so what it says of a failure is the one sign of it. The lines are",
  "# read where that can be taken down, with the trace of the shell off (it is",
  "# written to the same place), and three things come back, a NUL after each:",
  "# what was said, the lines, their number.",
  `refs=""`,
  `ref_count=""`,
  `ref_said=""`,
  "if { exec 3<&0; } 2> /dev/null; then",
  "  {",
  "    IFS= read -r -d '' ref_said",
  "    IFS= read -r -d '' refs",
  "    IFS= read -r -d '' ref_count",
  "  } < <(",
  "    {",
  "      { set +x; } 2> /dev/null",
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
  `    echo "pre-push: the lines git gives for the refs of the push could not be read: the push is refused. What was written while they were read is above. It is what \\\`read\\\` says of a standard input that cannot be read; a warning of the shell written at that moment is taken for the same." >&2`,
  "    status=1",
  `    refs=""`,
  "    ref_count=0",
  "  else",
  `    case "\${ref_count}" in`,
  "      '' | *[!0-9]*)",
  `        echo "pre-push: the lines git gives for the refs of the push could not be read: the push is refused. Nothing came back of the reading (the shell could not make the process substitution it is done in)." >&2`,
  "        status=1",
  `        refs=""`,
  "        ref_count=0",
  "        ;;",
  "    esac",
  "  fi",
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
        "# the other blocks except `status`, which a step sets to 1 and to nothing",
        "# else. No `exec` and no `exit` inside a block: either would skip the steps",
        "# after it.",
        "",
        "status=0",
        "",
      ]
    | PrePush => [
        "#!/usr/bin/env bash",
        "",
        "# Pre-push hook: the steps below run in the order written, each in a block",
        "# of its own between its two marker lines. A step that refuses the push sets",
        "# status=1 and the hook goes on; the hook's last line exits with the status.",
        "#",
        "# git gives the hook the remote's name and URL as arguments, and one line",
        "# for each ref of the push on the standard input: <local ref> <local name>",
        "# <remote ref> <remote name>. The first step reads the lines, once, into",
        "# `refs`, with their number in `ref_count`, and a step that needs them gets",
        "# them from there. No step stands above that one.",
        "#",
        "# Adding a step: a new block before the last line, with nothing shared with",
        "# the other blocks except `status`, which a step sets to 1 and to nothing",
        "# else, and `refs` and `ref_count`, which a step reads and does not set. No",
        "# `exec` and no `exit` inside a block: either would skip the steps after it.",
        "",
        "status=0",
        "",
      ]
    }

  let text = lines => lines->Array.join("\n") ++ "\n"
)

// What the installer writes into a hook file: a block of lines between its two marker
// lines, and where it goes in a file that has none.
type where =
  // Right below `status=0`, before the steps the file has.
  | AtTheTop
  // Before the frame's last line, after the steps the file has.
  | AtTheEnd
type part = {first: string, last: string, lines: array<string>, where: where}

%%private(
  // The blocks of a hook, in the order they stand in: the one of the check, and above it
  // in pre-push the one that reads the lines of the push.
  let partsOf = (hook, project) => {
    let check = {first, last, lines: block(hook, project), where: AtTheEnd}
    switch hook {
    | PreCommit => [check]
    | PrePush => [
        {first: firstOfReading, last: lastOfReading, lines: reading, where: AtTheTop},
        check,
      ]
    }
  }

  let marked = ({first, last, lines}) => [first]->Array.concat(lines)->Array.concat([last])
)

// The file the installer makes where there is none: the frame, and its blocks as the
// steps.
let whole = (hook, project) =>
  hook
  ->frame
  ->Array.concat(hook->partsOf(project)->Array.flatMap(part => part->marked->Array.concat([""])))
  ->Array.concat([ends])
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
//   - in pre-push, the block that reads the lines of the push, with nothing but
//     comments and empty lines between `status=0` and it, and above the block of the
//     check: it reads the standard input, which can be read once, and no step comes
//     before it;
//   - outside the blocks, no line that is not a comment has
//       - a word that can end the hook or hand it over before its last line: exit, exec,
//         return, eval, source, trap, kill, or a `.` that stands as a word of its own
//         before another word;
//       - a here-document, which can take the lines below it for its text;
//       - the word `status`, but as `status=1`, a word of its own;
//       - in pre-push, the word `ref_count` but as `${ref_count}` or `$ref_count`, or the
//         word `refs` but as `${refs}`, `${refs-}`, `$refs`, or before a `/` and a name
//         (refs/heads/main);
//       - a word that changes the folder (cd, pushd, popd) where the change can outlive
//         the line: anywhere but inside a subshell that the line itself opens and
//         closes, a group in parentheses or a `$(…)` (`subshells`). The steps below
//         such a line would run in the other folder, the block of the check among
//         them: it looks for the command from the folder it is in, and the check
//         answers for the repository it finds there, which in a clone kept inside the
//         working tree is that clone;
//   - neither the line above a block nor the line above the last line ends with a
//     backslash, which would join the next line to it;
//   - bash reads what stands above each block as whole commands, and what stands above
//     the last line too (`parses`: bash -n). So neither is inside something that was
//     opened above it and is closed below: an `if`, a function, a quote.
//
// The words are looked for wherever they stand in a line, and not where a command can
// begin: where that is, only a reader of the shell's whole grammar knows (after a
// reserved word, an operator, an assignment before a command, `command` and `builtin`,
// a `!`, a `time`, and more), and a list of such places is a list with gaps. So a `.`
// that is a word of its own before another word is taken for the command that reads a
// file, also where it is an argument (`find . -name x`), and `status` for the variable,
// also where it is another word (`git status`). A step that needs one of them has it in
// a script of its own, which the step runs.
//
// A line that follows a line ending with a backslash is no comment, whatever it begins
// with: the shell joins it to the line above.
//
// What this does not see is what is written so as not to be seen, or what is no word at
// all: a word with a part of it quoted or escaped, lines of a quote that begin with a
// `#`, a `set -n`, a first line that names something else than a shell to run the file.
// The conditions guard against mistakes.
%%private(
  // The places of a line among these lines.
  let placesOf = (lines, line) =>
    lines->Array.reduceWithIndex([], (places, found, index) =>
      found == line ? places->Array.concat([index]) : places
    )

  // A line that does nothing by itself: an empty one, or a comment.
  let plain = line => {
    let line = line->String.trim
    line == "" || line->String.startsWith("#")
  }

  let continues = line => line->String.trimEnd->String.endsWith("\\")

  // For each line, whether it does nothing: an empty one or a comment, that the line
  // above does not go on into.
  let silences = lines =>
    lines->Array.reduce([], (silences, line) => {
      let joined = switch (silences->Array.at(-1), lines->Array.get(silences->Array.length - 1)) {
      | (Some(false), Some(above)) => above->continues
      | _ => false
      }
      silences->Array.concat([line->plain && !joined])
    })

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
  // A `.` as a word of its own, before another word (and not before what ends a
  // command): wherever it stands.
  let sourcing = /(^|[\s;&|(){}!`])\.\s+[^\s;&|)}]/

  // A name as a word of its own.
  let word = name => RegExp.fromString(`(^|[^A-Za-z0-9_])${name}($|[^A-Za-z0-9_])`)
  let status = "status"->word
  let statusToOne = /(^|\s)status=1(?=$|[\s;])/g
  let refCount = "ref_count"->word
  let refCountRead = /\$\{ref_count\}|\$ref_count(?![A-Za-z0-9_])/g
  let refs = "refs"->word
  let refsRead = /\$\{refs-?\}|\$refs(?![A-Za-z0-9_])|(^|[^A-Za-z0-9_])refs(?=\/[A-Za-z])/g

  // For each character of a line, whether it stands inside a subshell that the line
  // itself opens and closes: what changes the folder there cannot outlive the line.
  //
  // It is a reading of one line, and no shell. A parenthesis counts outside quotes, and
  // inside double quotes after a `$`; a backslash takes the next character out of the
  // count, but between single quotes. Whatever does not come out even is taken for no
  // subshell at all, for the whole line: a `)` that closes nothing (the pattern of a
  // `case`), a group or a quote that the line leaves open. Between backticks nothing
  // counts as one: what is there is not read. What a character stands in, from the
  // outside in, is a subshell (a group in parentheses or a `$(…)`) or one of the three
  // kinds of quotes.
  let subshells = line => {
    let stack = ref(list{})
    let skip = ref(false)
    let broken = ref(false)
    let before = ref("")
    let marks =
      line
      ->String.split("")
      ->Array.map(char => {
        let inside = stack.contents->List.some(within => within == #Subshell)
        let opens = within => stack := list{within, ...stack.contents}
        let closes = () => stack := stack.contents->List.tail->Option.getOr(list{})
        if skip.contents {
          skip := false
        } else {
          switch (stack.contents->List.head, char) {
          | (Some(#Single), "'") | (Some(#Ticks), "`") | (Some(#Double), "\"") => closes()
          | (Some(#Single), _) => ()
          | (_, "\\") => skip := true
          | (Some(#Ticks), _) => ()
          | (Some(#Double), "`") => opens(#Ticks)
          | (Some(#Double), "(") if before.contents == "$" => opens(#Subshell)
          | (Some(#Double), _) => ()
          | (_, "'") => opens(#Single)
          | (_, "\"") => opens(#Double)
          | (_, "`") => opens(#Ticks)
          | (_, "(") => opens(#Subshell)
          | (Some(#Subshell), ")") => closes()
          | (None, ")") => broken := true
          | _ => ()
          }
        }
        before := char
        inside
      })
    broken.contents || stack.contents != list{} ? marks->Array.map(_ => false) : marks
  }

  // A word that changes the folder the hook is in.
  let changing = /(^|[^A-Za-z0-9_.\/-])(cd|pushd|popd)(?=$|[^A-Za-z0-9_.\/-])/g

  // Whether a line changes the folder where the change can outlive the line: one of
  // those words outside every subshell the line itself opens and closes.
  let changesFolder = line => {
    let inside = line->subshells
    line
    ->String.replaceRegExpBy2Unsafe(changing, (
      ~match,
      ~group1,
      ~group2 as _,
      ~offset,
      ~input as _,
    ) => {
      // The word stands after what is before it.
      let at = offset + group1->String.length
      inside->Array.get(at)->Option.getOr(false) ? match : `${group1}\u0000`
    })
    ->String.includes("\u0000")
  }

  // Why a line outside the block cannot stand in a hook file with the block: None when
  // nothing in it says so.
  let wrongIn = (line, hook) =>
    if line->changesFolder {
      Some(
        "changes the folder (cd, pushd, popd) where the change can outlive the line: the steps below, the block of the check among them, would run in the other folder, and the check would answer for the repository it finds there. A step that changes folder does so in a subshell, on one line (`(cd web && a-step) || status=1`), or in a script of its own",
      )
    } else if ending->RegExp.test(line) {
      Some(
        "has a word that can end the hook, or hand it over, before its last line (exit, exec, return, eval, source, trap, kill): whether the block is reached, and the hook exits with its status, is not guessed at",
      )
    } else if sourcing->RegExp.test(line) {
      Some(
        "has a `.` as a word of its own before another word. That is the command that reads a file into the hook, and the file can end the hook. Where a command begins is not read, so a dot that is an argument is refused as well (`eslint . --fix`, `find . -name a-file`): such a step goes into a script of the project's own, which the hook file runs",
      )
    } else if line->String.includes("<<") {
      Some("has a here-document, which can take the lines below it for its text")
    } else if status->RegExp.test(line->String.replaceRegExp(statusToOne, "$1")) {
      Some(
        "has the word `status` otherwise than as `status=1`, a word of its own: with a space before it, or the start of the line, and a space, a `;` or the end of the line after it (`a-step || status=1`). Whether another form sets the status of the hook, which the block set, is not guessed at",
      )
    } else if (
      hook == PrePush &&
        (refCount->RegExp.test(line->String.replaceRegExp(refCountRead, "")) ||
          refs->RegExp.test(line->String.replaceRegExp(refsRead, "$1")))
    ) {
      Some(
        "has the word `refs` or `ref_count` otherwise than to read it (`${refs}`, `${ref_count}`): the block read them for every step",
      )
    } else {
      None
    }

  // Whether the hook file of these lines is one in which the blocks, which stand at
  // these places (from the first marker line to the last, in their order), are reached
  // and the status is kept: Ok, or why not. The lines are those the installer would
  // write; a reason names a line by the number it has in the file as it is, which
  // `numbers` has for each line that is in that file (counted from 0).
  let framed = (lines, hook, ~places, ~numbers, ~parses) => {
    let numberOf = index => numbers->Array.get(index)->Option.getOr(index) + 1
    let silent = lines->silences
    let isSilent = index => silent->Array.get(index)->Option.getOr(true)
    let between = (from, to_) =>
      Array.fromInitializer(~length=max(0, to_ - from), index => from + index)
    let inBlock = index => places->Array.some(((from, to_)) => index >= from && index <= to_)
    // Whether the last line of these that does something goes on into the next.
    let goesOn = lines =>
      lines
      ->Array.findLastIndex(line => !(line->plain))
      ->(index => index >= 0 && lines->Array.getUnsafe(index)->continues)
    let top = places->Array.get(0)->Option.mapOr(0, ((from, _)) => from)
    let bottom = places->Array.at(-1)->Option.mapOr(0, ((_, to_)) => to_)
    // The blocks stand one below the other, in their order.
    let ordered =
      places->Array.everyWithIndex(((from, _), index) =>
        index == 0 || places->Array.get(index - 1)->Option.mapOr(true, ((_, above)) => above < from)
      )
    switch (lines->placesOf("status=0"), lines->placeOfExit) {
    | ([status], Some(exit))
      if status < top && exit > bottom && between(0, status)->Array.every(isSilent) =>
      let wrong =
        lines
        ->Array.mapWithIndex((line, index) =>
          index->isSilent || index == status || index == exit || index->inBlock
            ? None
            : line
              ->wrongIn(hook)
              ->Option.map(why => `line ${index->numberOf->Int.toString} ${why}`)
        )
        ->Array.findMap(found => found)
      let aboves =
        places
        ->Array.map(((from, _)) => lines->Array.slice(~start=0, ~end=from))
        ->Array.concat([lines->Array.slice(~start=0, ~end=exit)])
      if !ordered {
        Error(
          "its blocks do not stand in their order: the one that reads the lines of the push above the one of the check",
        )
      } else if hook == PrePush && !(between(status + 1, top)->Array.every(isSilent)) {
        Error(
          "the block that reads the lines of the push is not the first step of the hook, right below `status=0`: a standard input can be read once, and a step above the block could have read it",
        )
      } else {
        switch wrong {
        | Some(why) => Error(why)
        | None if aboves->Array.some(goesOn) =>
          Error(
            "the line above a block, or above the last line, ends with a backslash, which joins the next line to it: the block would not be run as it is written, or the hook would not exit with its status",
          )
        | None if !(aboves->Array.every(above => above->text->parses)) =>
          Error(
            "bash does not read what stands above a block, or above the last line, as whole commands (`bash -n`): the block or the last line would be inside something that is opened above it (an `if`, a function, a quote), or bash could not be asked",
          )
        | None => Ok()
        }
      }
    | _ => Error(shape)
    }
  }

  // What the installer would write is made of lines of the file, each with the place it
  // has there (counted from 0), and of lines of the installer's own, which have none
  // (-1).
  let own = lines => lines->Array.map(line => (line, -1))
  let texts = lines => lines->Array.map(((line, _)) => line)

  // A block put into lines that have none of it, before the line at this place, with an
  // empty line on either side of it.
  let put = (lines, part, ~before) => {
    let above = lines->Array.slice(~start=0, ~end=before)
    let below = lines->Array.slice(~start=before)
    above
    ->Array.concat(
      switch above->Array.at(-1) {
      | Some(("", _)) | None => []
      | Some(_) => [""]->own
      },
    )
    ->Array.concat(part->marked->own)
    ->Array.concat(
      switch below->Array.get(0) {
      | Some(("", _)) => []
      | Some(_) | None => [""]->own
      },
    )
    ->Array.concat(below)
  }

  // Where a block stands in these lines: its two marker lines, each once and in their
  // order. Ok(None) when neither is there, an Error when they are no pair.
  let placeOf = (lines, {first, last}) =>
    switch (lines->placesOf(first), lines->placesOf(last)) {
    | ([from], [to_]) if from < to_ => Ok(Some((from, to_)))
    | ([], []) => Ok(None)
    | _ => Error()
    }

  // The lines with this block as this version writes it: written again where it
  // stands, between its marker lines, which stay, or put in where it goes. An Error
  // when the file has not the line the block goes by.
  let withPart = (lines, part) =>
    switch lines->texts->placeOf(part) {
    | Error() => Error(shape)
    | Ok(Some((from, to_))) =>
      Ok(
        lines
        ->Array.slice(~start=0, ~end=from + 1)
        ->Array.concat(part.lines->own)
        ->Array.concat(lines->Array.slice(~start=to_)),
      )
    | Ok(None) =>
      switch (part.where, lines->texts->placesOf("status=0"), lines->texts->placeOfExit) {
      | (AtTheTop, [status], Some(_)) => Ok(lines->put(part, ~before=status + 1))
      | (AtTheEnd, _, Some(exit)) => Ok(lines->put(part, ~before=exit))
      | _ => Error(shape)
      }
    }
)

// What becomes of the hook file of this text, None where there is no file, for this hook
// of this project. A file is changed between the marker lines of a block or, where it
// has not the block, by the block put into it: the one of the check before the last
// line, after the steps the file has; the one of pre-push that reads the lines of the
// push right below `status=0`, before them. Never anywhere else. And only a file in
// which the blocks do their work, as far as its text tells (the conditions are above
// `framed`): any other is left as it is, and the reason names the line it is about by
// its number in the file as it is. `parses` says whether bash reads a text as whole
// commands, without running any.
let place = (file, hook, project, ~parses) =>
  switch file {
  | None => Created(whole(hook, project))
  | Some(file) =>
    let lines = file->String.split("\n")
    let parts = hook->partsOf(project)
    let found = parts->Array.map(part => lines->placeOf(part))
    // Whether the block of the check is in the file: the last of the blocks.
    let has = switch found->Array.at(-1) {
    | Some(Ok(Some(_))) => true
    | _ => false
    }
    let left = reason => has ? Unsound(reason) : ByHand(reason)
    if found->Array.some(Result.isError) {
      ByHand(
        `its marker lines are not one pair, \`${first}\` and after it \`${last}\`, each once${hook ==
            PrePush
            ? `, and the same of \`${firstOfReading}\` and \`${lastOfReading}\``
            : ""}`,
      )
    } else {
      switch parts->Array.reduce(Ok(lines->Array.mapWithIndex((line, index) => (line, index))), (
        lines,
        part,
      ) => lines->Result.flatMap(lines => lines->withPart(part))) {
      | Error(reason) => left(reason)
      | Ok(numbered) =>
        let written = numbered->texts
        let places = parts->Array.filterMap(part =>
          switch written->placeOf(part) {
          | Ok(place) => place
          | Error() => None
          }
        )
        switch written->framed(
          hook,
          ~places,
          ~numbers=numbered->Array.map(((_, number)) => number),
          ~parses,
        ) {
        | Error(reason) => left(reason)
        | Ok() if written == lines => Unchanged
        | Ok() => has ? Replaced(written->Array.join("\n")) : Added(written->Array.join("\n"))
        }
      }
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
