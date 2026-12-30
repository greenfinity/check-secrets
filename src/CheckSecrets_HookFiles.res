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
    "# node_modules first; a linked worktree that has none uses the main",
    `# worktree's, and says so. With neither, the ${hook->action} is refused.`,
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
    "  echo \"check-secrets-hook: this worktree has no check-secrets installed: using the one of the main worktree (${check_secrets_main}${check_secrets_below}/node_modules)\" >&2",
    "fi",
  ]

  // The lines of the block that run the command, when it was found.
  let runs = hook => {
    let options = "--in \"${check_secrets_folder}\" --node-hint \"${check_secrets_node}\" --install-hint \"${check_secrets_install}\""
    switch hook {
    | PreCommit => `  "\${check_secrets_hook}" ${options} --staged || status=1`
    | PrePush =>
      `  printf '%s' "\${refs-}" | "\${check_secrets_hook}" ${options} --pushed "\${1:-}" "\${2:-}" "\${ref_count}" || status=1`
    }
  }

  // The lines of the block that refuse, when the command is in neither place: in the
  // words the command itself has for a check that did not answer.
  let refuses = hook => {
    let action = hook->action
    [
      "  check_secrets_where=\"${check_secrets_folder:+ in ${check_secrets_folder}/}\"",
      "  check_secrets_there=\"${check_secrets_main:+, nor in ${check_secrets_main}${check_secrets_below} (the main worktree)}\"",
      "  check_secrets_first=\"${check_secrets_node:+${check_secrets_node} && }\"",
      "  check_secrets_named=\"${check_secrets_node:+\\`${check_secrets_node}\\`, }\"",
      "  printf '%s\\n' \\",
      "    \"check-secrets-hook: check-secrets is not installed: there is no ${check_secrets_command} in ${check_secrets_top:-a worktree that git does not name}${check_secrets_below}${check_secrets_there}. Run \\`${check_secrets_first}${check_secrets_install}\\`${check_secrets_where}.\" \\",
      `    "check-secrets-hook: the ${action} is refused: check-secrets did not answer (the reason is above). A ${action} goes through only when the check ran and said \\"no\\"." \\`,
      "    \"  - Where the reason says what to run (${check_secrets_named}\\`${check_secrets_install}\\`${check_secrets_where}), run it and try again.\" \\",
      "    \"  - Otherwise an agent stops and reports the reason. It does not use --no-verify here either.\" >&2",
      "  status=1",
    ]
  }

  let decides = hook =>
    switch hook {
    | PreCommit =>
      ["if [ -n \"${check_secrets_hook}\" ]; then", hook->runs, "else"]
      ->Array.concat(hook->refuses)
      ->Array.concat(["fi"])
    | PrePush =>
      [
        "if [ \"${ref_count+read}\" != 'read' ]; then",
        "  echo \"check-secrets-hook: the push is refused: the lines git gives for the refs of the push were not read before this step. The hook reads them once, into \\`refs\\` and \\`ref_count\\`, before its steps (the README of @greenfinity/check-secrets, \\\"Hooks\\\").\" >&2",
        "  status=1",
        "elif [ -n \"${check_secrets_hook}\" ]; then",
        hook->runs,
        "else",
      ]
      ->Array.concat(hook->refuses)
      ->Array.concat(["fi"])
    }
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
// has these lines as they stand: the block refuses a push whose lines were not read, and
// a standard input can be read once.
let reads = [
  `refs=""`,
  "ref_count=0",
  "if { exec 3<&0; } 2> /dev/null; then",
  `  while IFS= read -r ref_line <&3 || [ -n "\${ref_line}" ]; do`,
  `    [ -n "\${ref_line}" ] || continue`,
  `    refs="\${refs}\${ref_line}`,
  `"`,
  "    ref_count=$((ref_count + 1))",
  "  done",
  "  exec 3<&-",
  "else",
  `  echo "pre-push: the lines git gives for the refs of the push could not be read (no standard input): the push is refused" >&2`,
  "  status=1",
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
        "# A standard input that is not there is not \"no refs\": the push is refused.",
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
  // The block is in the file as this version writes it.
  | Unchanged
  // The file is of another shape than the frame: where the block goes in it is not
  // guessed at. Why.
  | ByHand(string)

%%private(
  // The places of a line among these lines.
  let placesOf = (lines, line) =>
    lines->Array.reduceWithIndex([], (places, found, index) =>
      found == line ? places->Array.concat([index]) : places
    )

  // Whether these lines stand in those, one after the other, from this place on.
  let standAt = (lines, these, place) =>
    these->Array.everyWithIndex((line, index) => lines->Array.get(place + index) == Some(line))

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
// neither of them, by the block put before its last line; never anywhere else.
let place = (file, hook, project) =>
  switch file {
  | None => Created(whole(hook, project))
  | Some(file) =>
    let lines = file->String.split("\n")
    switch (lines->placesOf(first), lines->placesOf(last)) {
    | ([from], [to_]) if from < to_ =>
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
    | ([], []) =>
      switch (lines->placesOf("status=0"), lines->placeOfExit) {
      | ([status], Some(exit)) if status < exit =>
        let read =
          lines
          ->placesOf(reads->Array.getUnsafe(0))
          ->Array.some(place => place > status && place < exit && lines->standAt(reads, place))
        switch hook {
        | PrePush if !read =>
          ByHand(
            "it does not read the lines git gives for the refs of the push as the block needs them: once, before its steps, into `refs` and `ref_count`",
          )
        | PreCommit | PrePush => Added(lines->added(hook, project, ~before=exit))
        }
      | _ =>
        ByHand(
          `it is not of the shape the block is put into: one line \`status=0\` near its top, and \`${ends}\` as its last line`,
        )
      }
    | _ =>
      ByHand(`its marker lines are not one pair, \`${first}\` and after it \`${last}\`, each once`)
    }
  }

// Whether the block of this text's file is the one this version writes for this hook of
// this project.
type matched =
  | Matches
  // It has the block, and another one.
  | Differs
  // It has no block, or marker lines that are no pair.
  | NoBlock

let matches = (file, hook, project) =>
  switch file->Some->place(hook, project) {
  | Unchanged => Matches
  | Replaced(_) => Differs
  | Created(_) | Added(_) | ByHand(_) => NoBlock
  }
