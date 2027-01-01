// The hook files as texts: the block `check-secrets install-hooks` writes, the file it
// makes where there is none, and where the block goes in a file that is there
// (CheckSecrets_HookFiles). No file is read or written here, and no hook runs: what a
// commit and a push do through these texts is in __tests__/hooks/test-hooks. bash is
// asked whether it reads a text as whole commands (bash -n), and runs none of it.
open Vitest
open Expect
open CheckSecrets_HookFiles

// Whether bash reads a text as whole commands: bash itself is asked, as the installer
// asks it, and runs none of the text.
let parses = CheckSecrets_InstallHooks.parses(
  ~cwd=NodeJs.Process.process->NodeJs.Process.cwd,
  ~environment=None,
)
let place = (file, hook, project) => place(file, hook, project, ~parses)
let matches = (file, hook, project) => matches(file, hook, project, ~parses)

// Which of the reasons a reason is, by a word of it.
let which = reason =>
  [
    ("of the shape", "shape"),
    ("a word that can end the hook", "ends"),
    ("changes the folder", "folder"),
    ("a `.` as a word of its own", "dot"),
    ("here-document", "here-document"),
    ("has the word `status`", "status"),
    ("has the word `refs`", "refs"),
    ("ends with a backslash", "backslash"),
    ("bash does not read", "bash"),
    ("is not the first step", "first"),
    ("do not stand in their order", "order"),
    ("marker lines", "markers"),
  ]
  ->Array.findMap(((words, name)) => reason->String.includes(words) ? Some(name) : None)
  ->Option.getOr(reason)

// What became of a file, and why when it was left as it is.
let byHandOr = placed =>
  switch placed {
  | ByHand(reason) => `by hand: ${reason->which}`
  | Unsound(reason) => `not reached: ${reason->which}`
  | Created(_) | Added(_) | Replaced(_) | Unchanged => "written"
  }

let matchedOr = matched =>
  switch matched {
  | Matches => "matches"
  | Differs => "differs"
  | NotReached(reason) => `not reached: ${reason->which}`
  | NoBlock => "no block"
  }

// A project whose package.json is in a folder below the top, and one that has it at the
// top and no word for its node.
let below = {folder: "web", node: "nvm use", install: "yarn install"}
let atTheTop = {folder: "", node: "", install: "npm install"}

// The block with its two marker lines, as it stands in a file.
let marked = (hook, project) =>
  [first]->Array.concat(block(hook, project))->Array.concat([last])->Array.join("\n")

// The block of pre-push that reads the lines of the push, with its two marker lines.
let markedReading =
  [firstOfReading]->Array.concat(reading)->Array.concat([lastOfReading])->Array.join("\n")

// A hook file of the frame with one step of the project's own, and no block.
let framed = "#!/bin/bash\n\nstatus=0\n\n# >>> a step >>>\na-step || status=1\n# <<< a step <<<\n\nexit \"${status}\"\n"

// A pre-push hook of the frame with one step of the project's own, which takes the lines
// of the push from where the block reads them to, and no block.
let stepOfPush = `# >>> a step >>>\nprintf '%s' "\${refs}" | a-step "\${ref_count}" refs/heads/main || status=1\n# <<< a step <<<`
let framedPush = `#!/bin/bash\n\nstatus=0\n\n${stepOfPush}\n\nexit "\${status}"\n`

"the hook files, where there is no file"->describe(() => {
  "the file is made: the frame, with the block as its one step"->test(() => {
    None->place(PreCommit, below)->expect->toEqual(Created(whole(PreCommit, below)))
  })
  "the frame is a script of bash that sets the status at its top and exits with it"->test(() => {
    let text = whole(PreCommit, below)
    (
      text->String.startsWith("#!/usr/bin/env bash\n"),
      text->String.includes("\nstatus=0\n\n# >>> check-secrets >>>\n"),
      text->String.endsWith("\n# <<< check-secrets <<<\n\nexit \"${status}\"\n"),
    )
    ->expect
    ->toEqual((true, true, true))
  })
  // A standard input is read once: a block of its own reads it, and is the first step.
  "in pre-push the block that reads the lines of the push stands right below the status, above the other"->test(
    () => {
      whole(PrePush, below)
      ->expect
      ->toEqual(
        `${whole(PrePush, below)
          ->String.split("\nstatus=0\n")
          ->Array.get(0)
          ->Option.getOr("")}\nstatus=0\n\n${markedReading}\n\n${marked(
            PrePush,
            below,
          )}\n\nexit "\${status}"\n`,
      )
    },
  )
  "it reads the standard input with the shell's own read, through a descriptor of its own"->test(
    () => {
      reading
      ->Array.filter(line => /3<&|<&3/->RegExp.test(line))
      ->expect
      ->toEqual([
        "if { exec 3<&0; } 2> /dev/null; then",
        "      while IFS= read -r ref_line <&3 || [ -n \"${ref_line}\" ]; do",
        "  exec 3<&-",
      ])
    },
  )
  // What `read` says of a failure is taken down where a trace would be written too.
  "it reads the lines with the trace of the shell off"->test(() => {
    reading
    ->Array.get(reading->Array.findIndex(line => line == "    {") + 1)
    ->expect
    ->toEqual(Some("      { set +x; } 2> /dev/null"))
  })
  "it sets the status to nothing but 1, and no name but those the steps below take"->test(() => {
    reading
    ->Array.filterMap(
      line =>
        switch line->String.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$/) {
        | Some([_, Some("status"), Some(value)]) => Some(`status=${value}`)
        | Some([_, Some(name), _]) => Some(name)
        | _ => None
        },
    )
    ->Set.fromArray
    ->Set.toArray
    ->Array.toSorted(String.compare)
    ->expect
    ->toEqual(["IFS", "ref_count", "ref_said", "refs", "status=1"])
  })
  "the frame of pre-commit reads no standard input"->test(() => {
    whole(PreCommit, below)->String.includes("ref_count")->expect->toBe(false)
  })
  "a file that was made has the block of this version"->test(() => {
    hooks
    ->Array.map(hook => whole(hook, below)->matches(hook, below))
    ->expect
    ->toEqual([Matches, Matches])
  })
})

"the hook files, the block"->describe(() => {
  "has the project's values, each as one word of the shell"->test(() => {
    block(PreCommit, below)
    ->Array.filter(line => /^check_secrets_(folder|node|install)=/->RegExp.test(line))
    ->expect
    ->toEqual([
      "check_secrets_folder='web'",
      "check_secrets_node='nvm use'",
      "check_secrets_install='yarn install'",
    ])
  })
  "has them empty where the project has none"->test(() => {
    block(PrePush, atTheTop)
    ->Array.filter(line => /^check_secrets_(folder|node|install)=/->RegExp.test(line))
    ->expect
    ->toEqual([
      "check_secrets_folder=''",
      "check_secrets_node=''",
      "check_secrets_install='npm install'",
    ])
  })
  "keeps a folder with a quote and a space in its name one word"->test(() => {
    block(PreCommit, {...below, folder: "it's here"})
    ->Array.includes("check_secrets_folder='it'\\''s here'")
    ->expect
    ->toBe(true)
  })
  "is the same text for every project, but for the three values"->test(() => {
    let rest = project =>
      block(PrePush, project)->Array.filter(
        line => !(/^check_secrets_(folder|node|install)=/->RegExp.test(line)),
      )
    below->rest->expect->toEqual(atTheTop->rest)
  })
  "of pre-commit runs the command for the staged changes, and keeps how it ended"->test(() => {
    block(PreCommit, below)
    ->Array.filter(line => line->String.includes("\"${check_secrets_hook}\" --in"))
    ->expect
    ->toEqual([
      "  \"${check_secrets_hook}\" --in \"${check_secrets_folder}\" --node-hint \"${check_secrets_node}\" --install-hint \"${check_secrets_install}\" --no-as 21 --staged || check_secrets_answer=$?",
    ])
  })
  // 0 is what a file that did nothing ends with: an empty one in the place of the command.
  hooks->Array.forEach(hook =>
    `of ${hook->name} takes for a "no" the status it asked the command for, and nothing else`->test(
      () => {
        let lines = block(hook, below)
        let from = lines->Array.findIndex(line => line == "  case \"${check_secrets_answer}\" in")
        let cut = line => line->String.slice(~start=0, ~end=28)
        lines
        ->Array.slice(~start=from - 2, ~end=from + 5)
        ->Array.map(cut)
        ->expect
        ->toEqual(
          [
            "  check_secrets_answer=0",
            lines->Array.getUnsafe(from - 1),
            "  case \"${check_secrets_answer}\" in",
            "    21) ;;",
            "    1 | 2) status=1 ;;",
            "    *) check_secrets_reason=\"${check_secrets_hook} ended with",
            "  esac",
          ]->Array.map(cut),
        )
      },
    )
  )
  "sets the status to nothing but 1"->test(() => {
    hooks
    ->Array.flatMap(hook => block(hook, below))
    ->Array.filter(line => !(line->String.trim->String.startsWith("#")))
    ->Array.filter(line => /(^|[^_])status=/->RegExp.test(line))
    ->Array.map(String.trim)
    ->Set.fromArray
    ->Set.toArray
    ->expect
    ->toEqual(["1 | 2) status=1 ;;", "status=1"])
  })
  "of pre-push gives the command the lines the frame read, their number, and git's two arguments"->test(
    () => {
      block(PrePush, below)
      ->Array.filter(line => line->String.includes("\"${check_secrets_hook}\" --in"))
      ->expect
      ->toEqual([
        "  printf '%s' \"${refs-}\" | \"${check_secrets_hook}\" --in \"${check_secrets_folder}\" --node-hint \"${check_secrets_node}\" --install-hint \"${check_secrets_install}\" --no-as 21 --pushed \"${1:-}\" \"${2:-}\" \"${ref_count}\" || check_secrets_answer=$?",
      ])
    },
  )
  // A standard input can be read once: the block leaves it to the one above it.
  "of pre-push reads no standard input itself, and refuses when the lines were not read"->test(
    () => {
      let lines = block(PrePush, below)
      (
        lines->Array.some(line => /\bread\b -|<&0|<&3|\bcat\b/->RegExp.test(line)),
        lines->Array.includes("if [ \"${ref_count+read}\" != 'read' ]; then"),
      )
      ->expect
      ->toEqual((false, true))
    },
  )
  "looks for the command in the worktree's own node_modules, then in the main worktree's"->test(
    () => {
      block(PreCommit, below)
      ->Array.filter(line => /^(if|elif) .*check_secrets_command/->RegExp.test(line))
      ->expect
      ->toEqual([
        "if [ -n \"${check_secrets_top}\" ] && [ -f \"${check_secrets_top}${check_secrets_below}/${check_secrets_command}\" ]; then",
        "elif [ -n \"${check_secrets_main}\" ] && [ -f \"${check_secrets_main}${check_secrets_below}/${check_secrets_command}\" ]; then",
      ])
    },
  )
  // Either would skip the steps after the block, and a here-document needs a temporary
  // file, without which a loop that reads one does not run.
  "has no exit, no here-document, and an exec for nothing but the standard input"->test(() => {
    hooks
    ->Array.flatMap(hook => block(hook, below))
    ->Array.concat(reading)
    ->Array.filter(line => !(line->String.trim->String.startsWith("#")))
    ->Array.filter(line => /\b(exit|exec)\b|<</->RegExp.test(line))
    ->expect
    ->toEqual(["if { exec 3<&0; } 2> /dev/null; then", "  exec 3<&-"])
  })
  "has no marker line in it"->test(() => {
    hooks
    ->Array.flatMap(hook => block(hook, below))
    ->Array.filter(line => line == first || line == last)
    ->expect
    ->toEqual([])
  })
  "names its variables after the package, so that no other step has them"->test(() => {
    hooks
    ->Array.map(
      hook =>
        block(hook, below)
        ->Array.filterMap(
          line =>
            switch line->String.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)=/) {
            | Some([_, Some(name)]) => Some(name)
            | _ => None
            },
        )
        ->Array.filter(name => !(name->String.startsWith("check_secrets_")) && name != "status")
        ->Set.fromArray
        ->Set.toArray
        ->Array.toSorted(String.compare),
    )
    ->expect
    ->toEqual([[], []])
  })
})

"the hook files, a file that has the block"->describe(() => {
  "is unchanged when the block is the one of this version"->test(() => {
    Some(whole(PrePush, below))->place(PrePush, below)->expect->toEqual(Unchanged)
  })
  "gets the block written again when it is another one, and nothing else is changed"->test(() => {
    let file = project =>
      `#!/bin/sh\n# the project's own lines\nstatus=0\nrepo_root="$(pwd)"\n\n${marked(
          PreCommit,
          project,
        )}\n\n# >>> another step >>>\nanother || status=1\n# <<< another step <<<\n\nexit "$status"\n`
    Some(atTheTop->file)->place(PreCommit, below)->expect->toEqual(Replaced(below->file))
  })
  "gets it written again when a line of it was changed by hand"->test(() => {
    Some(whole(PreCommit, below)->String.replace("1 | 2) status=1 ;;", "1 | 2) ;;"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Replaced(whole(PreCommit, below)))
  })
  "gets it written again with steps of the project's above it and below it"->test(() => {
    let file = block =>
      `status=0\nif [ -n "\${CI:-}" ]; then\n  a-step || status=1\nfi\n${block}\n"\${here}/tools/exec-step" || status=1\nexit "\${status}"\n`
    Some(file(`${first}\nan old block\n${last}`))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Replaced(file(marked(PreCommit, below))))
  })
  "keeps an empty block's place"->test(() => {
    Some(`status=0\n${first}\n${last}\nexit "\${status}"\n`)
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Replaced(`status=0\n${marked(PreCommit, below)}\nexit "\${status}"\n`))
  })
})

"the hook files, a file of the frame without the block"->describe(() => {
  "gets the block before its last line, after the steps it has"->test(() => {
    Some(framed)
    ->place(PreCommit, below)
    ->expect
    ->toEqual(
      Added(
        `#!/bin/bash\n\nstatus=0\n\n# >>> a step >>>\na-step || status=1\n# <<< a step <<<\n\n${marked(
            PreCommit,
            below,
          )}\n\nexit "\${status}"\n`,
      ),
    )
  })
  "gets an empty line before the block where there is none"->test(() => {
    Some("status=0\nexit \"${status}\"\n")
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Added(`status=0\n\n${marked(PreCommit, below)}\n\nexit "\${status}"\n`))
  })
  [`exit "$status"`, "exit ${status}", "exit $status"]->Array.forEach(ending =>
    `is taken for the frame with \`${ending}\` as its last line`->test(
      () => {
        Some(`status=0\n\n${ending}\n`)
        ->place(PreCommit, below)
        ->expect
        ->toEqual(Added(`status=0\n\n${marked(PreCommit, below)}\n\n${ending}\n`))
      },
    )
  )
  "is taken for the frame without a line end after its last line, and with empty lines after it"->test(
    () => {
      (
        Some("status=0\n\nexit \"${status}\"")->place(PreCommit, below),
        Some("status=0\n\nexit \"${status}\"\n\n\n")->place(PreCommit, below),
      )
      ->expect
      ->toEqual((
        Added(`status=0\n\n${marked(PreCommit, below)}\n\nexit "\${status}"`),
        Added(`status=0\n\n${marked(PreCommit, below)}\n\nexit "\${status}"\n\n\n`),
      ))
    },
  )
  // In pre-push a block of its own reads the lines of the push, which can be read once:
  // it is put in as the first step, and the block of the check after the steps the file
  // has, as in pre-commit.
  "of pre-push gets the block that reads the lines right below the status, and the other before the last line"->test(
    () => {
      Some(framedPush)
      ->place(PrePush, below)
      ->expect
      ->toEqual(
        Added(
          `#!/bin/bash\n\nstatus=0\n\n${markedReading}\n\n${stepOfPush}\n\n${marked(
              PrePush,
              below,
            )}\n\nexit "\${status}"\n`,
        ),
      )
    },
  )
  "of pre-push with nothing but the status and the exit gets the two between them"->test(() => {
    Some("status=0\nexit \"${status}\"\n")
    ->place(PrePush, below)
    ->expect
    ->toEqual(
      Added(`status=0\n\n${markedReading}\n\n${marked(PrePush, below)}\n\nexit "\${status}"\n`),
    )
  })
  "of pre-push that has the block that reads the lines already gets the other one"->test(() => {
    Some(`status=0\n\n${markedReading}\n\nexit "\${status}"\n`)
    ->place(PrePush, below)
    ->expect
    ->toEqual(
      Added(`status=0\n\n${markedReading}\n\n${marked(PrePush, below)}\n\nexit "\${status}"\n`),
    )
  })
  "with the block put into it has the block of this version, and a second run changes nothing"->test(
    () => {
      switch Some(framedPush)->place(PrePush, below) {
      | Added(text) => (text->matches(PrePush, below), Some(text)->place(PrePush, below))
      | _ => (NoBlock, Unchanged)
      }
      ->expect
      ->toEqual((Matches, Unchanged))
    },
  )
})

// Where the block goes in such a file is not guessed at: it is printed, to be pasted.
"the hook files, a file of another shape"->describe(() => {
  let byHand = placed =>
    switch placed {
    | ByHand(_) => "by hand"
    | Unsound(_) => "not reached"
    | Created(_) | Added(_) | Replaced(_) | Unchanged => "written"
    }
  [
    ("ends with exec", "#!/bin/sh\nstatus=0\nexec a-tool run pre-commit\n"),
    ("is a line of a tool that manages hooks", "a-tool lint-staged\n"),
    ("is empty", ""),
    ("exits with a status of its own", "#!/bin/sh\nstatus=0\na-step\nexit 0\n"),
    ("sets no status at its top", "#!/bin/sh\na-step\nexit \"${status}\"\n"),
    ("sets the status twice", "status=0\na-step\nstatus=0\nexit \"${status}\"\n"),
    ("sets the status after it exits", "exit \"${status}\"\nstatus=0\n"),
    (
      "runs something above the line that sets the status",
      "a-step\nstatus=0\nexit \"${status}\"\n",
    ),
    (
      "has the frame's lines indented, inside something",
      "main() {\n  status=0\n  exit \"${status}\"\n}\n",
    ),
    ("has line ends of another system", "status=0\r\nexit \"${status}\"\r\n"),
  ]->Array.forEach(((shape, file)) =>
    `a file that ${shape} is not written`->test(
      () => {
        Some(file)->place(PreCommit, below)->byHand->expect->toBe("by hand")
      },
    )
  )
  "a pre-push file of the frame whose steps set the lines of the push is not written"->test(() => {
    [
      framedPush->String.replace("# >>> a step >>>\n", "# >>> a step >>>\nref_count=0\n"),
      framedPush->String.replace("# >>> a step >>>\n", "# >>> a step >>>\nrefs=\"\"\n"),
    ]
    ->Array.map(file => Some(file)->place(PrePush, below)->byHandOr)
    ->expect
    ->toEqual(["by hand: refs", "by hand: refs"])
  })
  [
    ("the first marker line and not the last", `status=0\n${first}\nexit "\${status}"\n`),
    ("the last marker line and not the first", `status=0\n${last}\nexit "\${status}"\n`),
    ("the last marker line before the first", `status=0\n${last}\n${first}\nexit "\${status}"\n`),
    (
      "the block twice",
      `status=0\n${marked(PreCommit, below)}\n${marked(PreCommit, below)}\nexit "\${status}"\n`,
    ),
  ]->Array.forEach(((shape, file)) =>
    `a file with ${shape} is not written`->test(
      () => {
        Some(file)
        ->place(PreCommit, below)
        ->expect
        ->toEqual(
          ByHand(
            "its marker lines are not one pair, `# >>> check-secrets >>>` and after it `# <<< check-secrets <<<`, each once",
          ),
        )
      },
    )
  )
})

// A file of the frame's first and last line in which the hook can end, or be handed
// over, before it comes to its last line: a block put before that line might never be
// reached. Whether it would be is not guessed at.
"the hook files, a file of the frame in which the last line may not be reached"->describe(() => {
  let ended = "has a word that can end the hook, or hand it over, before its last line (exit, exec, return, eval, source, trap, kill): whether the block is reached, and the hook exits with its status, is not guessed at"
  // The reason says what else is refused by it, and what a step does then.
  let dotted = "has a `.` as a word of its own before another word. That is the command that reads a file into the hook, and the file can end the hook. Where a command begins is not read, so a dot that is an argument is refused as well (`eslint . --fix`, `find . -name a-file`): such a step goes into a script of the project's own, which the hook file runs"
  // A file of the frame with these lines as its steps.
  let having = steps => `#!/bin/bash\nstatus=0\n${steps}\nexit "\${status}"\n`
  [
    ("an exit under a condition", `if [ -n "\${SKIP:-}" ]; then exit 0; fi`),
    ("an exit after a test", `[ -z "\${CI:-}" ] || exit 0`),
    ("an exec", "exec a-tool run pre-commit"),
    ("an exec under a condition", "if command -v a-tool > /dev/null; then exec a-tool; fi"),
    ("a function that returns", "a_step() { a-tool || return 1; }\na_step || status=1"),
    ("a file that is sourced by the other name", "source ./tools/steps.sh"),
    ("a text that is run", `eval "\${STEPS}"`),
    ("a trap", "trap 'status=0' EXIT"),
    ("a signal to a process", "kill -TERM $$"),
  ]->Array.forEach(((what, steps)) =>
    `with ${what}, the block is not put in`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->expect->toEqual(ByHand(`line 3 ${ended}`))
      },
    )
  )
  [
    ("a file that is sourced", ". ./tools/steps.sh"),
    // Wherever a command can begin: the file that is read may end the hook.
    ("a file that is sourced under a condition", "if [ -s .h ]; then . ./.h; fi"),
    ("a file that is sourced otherwise", "if [ ! -s .h ]; then :; else . ./.h; fi"),
    ("a file that is sourced in a loop", "for one in a b; do . \"./${one}\"; done"),
    ("a file that is sourced as the condition of a loop", "while . ./.h; do :; done"),
    ("a file that is sourced after a not", "! . ./.h"),
    ("a file that is sourced after a time", "time . ./.h"),
    ("a file that is sourced after another command", "a-step && . ./.h"),
    ("a file that is sourced in a group", "{ . ./.h; }"),
    ("a file that is sourced in a group that is closed first", "{ :; } ; { :;}; . ./.h"),
    ("a file that is sourced with a variable set for it", "NVM_DIR=/a/folder . ./.h"),
    ("a file that is sourced through command", "command . ./.h"),
    ("a file that is sourced through builtin", "builtin . ./.h"),
  ]->Array.forEach(((what, steps)) =>
    `with ${what}, the block is not put in`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->expect->toEqual(ByHand(`line 3 ${dotted}`))
      },
    )
  )
  "the line is told by its number"->test(() => {
    Some(having("a-step || status=1\n\n# a comment\nanother-step || exit 3"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(ByHand(`line 6 ${ended}`))
  })
  "with a file that is sourced on the next line of a command, it is not put in"->test(() => {
    Some(having("a-step &&\\\n. ./.h"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(ByHand(`line 4 ${dotted}`))
  })
  // Where a command can begin is not read: a `.` of its own before another word is
  // taken for the command wherever it stands, and a step loses the dot as an argument.
  "a dot that is an argument before another word is taken for it as well"->test(() => {
    [
      "find . -name a-file || status=1",
      "npx eslint . --max-warnings 0 || status=1",
      "yarn prettier --check . --log-level warn || status=1",
    ]
    ->Array.map(steps => Some(having(steps))->place(PreCommit, below))
    ->expect
    ->toEqual(Array.make(~length=3, ByHand(`line 3 ${dotted}`)))
  })
  "a dot at the end of a command, in a name or in a path is none"->test(() => {
    Some(
      having(
        "a-step . || status=1\na-step ./a.file ../b . ; a-step a/. b... || status=1\ngit add .",
      ),
    )
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("written")
  })
  // The shell joins a line to the one above that ends with a backslash: such a line is
  // no comment, whatever it begins with.
  "a line that begins like a comment and is joined to the line above is read as a command"->test(
    () => {
      Some(having("echo a\\\n#b; exit 0"))
      ->place(PreCommit, below)
      ->expect
      ->toEqual(ByHand(`line 4 ${ended}`))
    },
  )
  // A step that changes folder leaves the steps below it in that folder, the block of
  // the check among them, which looks for the command from there: in a clone kept
  // inside the working tree, the check answers for the clone.
  [
    ("by itself", "cd nest"),
    ("before a command", "cd web && a-step || status=1"),
    ("after a command", "a-step; cd .."),
    ("under a condition", "if [ -d web ]; then cd web; fi"),
    ("in a group in braces, which is no subshell", "{ cd web; a-step; }"),
    ("in a function", "a_step() { cd web; }"),
    ("through builtin", "builtin cd web"),
    ("with pushd", "pushd web > /dev/null"),
    ("with popd", "popd"),
    ("after a subshell that is closed", "(a-step) ; cd web"),
    ("to a folder a subshell names", `here="$(pwd)"; cd "\${here}/web"`),
    ("in a group in parentheses that the line leaves open", "(cd web"),
    ("in a branch of a case, whose pattern closes nothing", `case "\${1:-}" in a) cd web ;; esac`),
    ("between backticks, which are not read", "a-step `cd web && pwd`"),
    ("after a parenthesis in a quote", `(echo "(" ) ; cd web ; echo ")"`),
    ("after a parenthesis behind a backslash", "echo \\( ; cd web ; echo \\)"),
  ]->Array.forEach(((how, steps)) =>
    `with a step that changes the folder ${how}, it is not put in`->test(
      () => {
        Some(having(steps))
        ->place(PreCommit, below)
        ->expect
        ->toEqual(
          ByHand(
            "line 3 changes the folder (cd, pushd, popd) where the change can outlive the line: the steps below, the block of the check among them, would run in the other folder, and the check would answer for the repository it finds there. A step that changes folder does so in a subshell, on one line (`(cd web && a-step) || status=1`), or in a script of its own",
          ),
        )
      },
    )
  )
  // Inside a subshell that the line itself opens and closes, the change ends with it.
  [
    ("in a group in parentheses", "(cd web && a-step) || status=1"),
    ("in such a group with a quoted folder", `( cd "\${here}/web" && a-step ) || status=1`),
    ("in such a group under a condition", "if ! (cd web && a-step); then status=1; fi"),
    ("in a subshell that names a folder", `here="$(cd "$(dirname "$0")" && pwd)"`),
    ("in a subshell that is an argument", `a-step "$(cd web && pwd)" || status=1`),
    ("in a group inside a group", "(a-step && (cd web && another-step)) || status=1"),
    ("in a group, after a parenthesis in a quote", `(echo "(" && cd web && a-step) || status=1`),
  ]->Array.forEach(((how, steps)) =>
    `a step that changes the folder ${how} is taken`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->byHandOr->expect->toBe("written")
      },
    )
  )
  "a name that has one of the words in it is none"->test(() => {
    Some(having("a-step --cd web || status=1\ntools/cd-step abcd cd.txt ./cd || status=1"))
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("written")
  })
  "with a here-document, which could take the block for its text, it is not put in"->test(() => {
    Some(having("cat << EOF\ntext"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(ByHand("line 3 has a here-document, which can take the lines below it for its text"))
  })
  // What sets a variable has many forms, and a list of them has gaps: the word itself
  // is not taken, but as `status=1`.
  [
    ("back to 0", "a-step || status=0"),
    ("to what a command ended with", "a-step\nstatus=$?"),
    ("by a count", "a-step || status+=1"),
    ("to 1 and something more", "a-step || status=10"),
    ("by reading it", "read -r status < a-file"),
    ("by reading it as the second name", "read -r one status < a-file"),
    ("by taking it away", "unset status"),
    ("as the name of a loop", "for status in 0; do :; done"),
    ("as the name of a choice", "select status in a b; do :; done"),
    ("by printf", "printf -v status '%s' 0"),
    ("by mapfile", "mapfile -t status < a-file"),
    ("by readarray", "readarray -t status < a-file"),
    ("by getopts", "getopts ab status"),
    ("in a function of its own", "a_step() { local status=0; }"),
    ("by typeset", "typeset status=0"),
    ("by export", "export status=0"),
    ("by declare", "declare -i status"),
    ("by counting down", "((status--))"),
    ("by counting down in an expansion", ": $((status-=1))"),
    ("by multiplying", ": $((status*=0))"),
    ("by let", "let status=0"),
    ("in an assignment of the shell's arithmetic", "(( status = 0 ))"),
  ]->Array.forEach(((how, steps)) =>
    `with a step that sets the status ${how}, it is not put in`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->byHandOr->expect->toBe("by hand: status")
      },
    )
  )
  // What a step loses by it: the word in any other use.
  [
    ("that reads the status", `[ "\${status}" -eq 0 ] && a-step`),
    ("that asks git for its status", "git status --porcelain > /dev/null || status=1"),
    ("that has the word as an argument", "a-step status || status=1"),
    ("that runs a file with the word in its name", "tools/status-of || status=1"),
  ]->Array.forEach(((which, steps)) =>
    `with a step ${which}, it is not put in either`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->byHandOr->expect->toBe("by hand: status")
      },
    )
  )
  // The form that is taken is a word of its own: the reason says what that needs.
  "a status=1 that is no word of its own is not taken, and the reason says what the form needs"->test(
    () => {
      ["yarn lint||status=1", "(yarn lint; status=1)", "yarn lint || status=1)"]
      ->Array.map(steps => Some(having(steps))->place(PreCommit, below))
      ->expect
      ->toEqual(
        Array.make(
          ~length=3,
          ByHand(
            "line 3 has the word `status` otherwise than as `status=1`, a word of its own: with a space before it, or the start of the line, and a space, a `;` or the end of the line after it (`a-step || status=1`). Whether another form sets the status of the hook, which the block set, is not guessed at",
          ),
        ),
      )
    },
  )
  "steps that set the status to 1, in the ways a step does, are taken"->test(() => {
    Some(
      having(
        "a-step || status=1\nif ! a-step; then status=1; fi\na-step || { echo refused >&2; status=1; }\na-step --statuses \"${the_status}\" || status=1",
      ),
    )
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("written")
  })
  "with a last step that goes on into the next line, it is not put in"->test(() => {
    [having("a-step --with \\"), having("a-step ||"), having("a-step |"), having("if a-step; then")]
    ->Array.map(file => Some(file)->place(PreCommit, below)->byHandOr)
    ->expect
    ->toEqual(["by hand: backslash", "by hand: bash", "by hand: bash", "by hand: bash"])
  })
  "with a quote that is not closed above the last line, it is not put in"->test(() => {
    Some(having("echo \"a step"))->place(PreCommit, below)->byHandOr->expect->toBe("by hand: bash")
  })
  // The words are looked for as words: a name that has one of them in it is none.
  "steps that only have such a word in a name, a condition that is closed, and status=1 are taken"->test(
    () => {
      let steps = `"\${here}/tools/exec-step" --exit-code || status=1\nif [ -n "\${CI:-}" ]; then\n  re-exit_ed=1 an-executable --returns || status=1\nfi\ncase "\${1:-}" in\n  a) a-step || status=1 ;;\nesac`
      Some(having(steps))
      ->place(PreCommit, below)
      ->expect
      ->toEqual(
        Added(
          `#!/bin/bash\nstatus=0\n${steps}\n\n${marked(PreCommit, below)}\n\nexit "\${status}"\n`,
        ),
      )
    },
  )
  "a comment may say any of the words"->test(() => {
    Some(
      having(
        "# no exit and no exec in a step: return nothing, eval nothing << here\na-step || status=1",
      ),
    )
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("written")
  })
})

// A file that has the block, where the text does not tell that the hook reaches it and
// exits with its status: the block is not taken for one that protects, by the installer
// or by --check, and the file is left as it is.
"the hook files, a file that has the block where the hook may not reach it"->describe(() => {
  let block = marked(PreCommit, below)
  let notReached = file => (
    Some(file)->place(PreCommit, below)->byHandOr,
    file->matches(PreCommit, below)->matchedOr,
  )
  [
    (
      "the last line is no longer the exit with the status",
      `status=0\n\n${block}\n\necho done\n`,
      "not reached: shape",
    ),
    (
      "the block is inside a condition",
      `status=0\nif false; then\n${block}\nfi\nexit "\${status}"\n`,
      "not reached: bash",
    ),
    (
      "the block is inside a function",
      `status=0\nsecrets() {\n${block}\n}\nexit "\${status}"\n`,
      "not reached: bash",
    ),
    (
      "the block is inside a loop that may not run",
      `status=0\nfor one in $(a-list); do\n${block}\ndone\nexit "\${status}"\n`,
      "not reached: bash",
    ),
    (
      "a step above the block can end the hook",
      `status=0\n[ -z "\${SKIP:-}" ] || exit 0\n${block}\nexit "\${status}"\n`,
      "not reached: ends",
    ),
    (
      "a step below the block can end the hook with a status of its own",
      `status=0\n${block}\na-step || exit 0\nexit "\${status}"\n`,
      "not reached: ends",
    ),
    (
      "a step below the block sets the status back",
      `status=0\n${block}\na-step && status=0\nexit "\${status}"\n`,
      "not reached: status",
    ),
    (
      "the status is set a second time",
      `status=0\n${block}\nstatus=0\nexit "\${status}"\n`,
      "not reached: shape",
    ),
    (
      "the status is set below the block only",
      `${block}\nstatus=0\nexit "\${status}"\n`,
      "not reached: shape",
    ),
    (
      "the exit stands above the block",
      `status=0\nexit "\${status}"\n${block}\n`,
      "not reached: shape",
    ),
    (
      "the step above the block goes on into it",
      `status=0\na-step ||\n${block}\nexit "\${status}"\n`,
      "not reached: bash",
    ),
  ]->Array.forEach(((what, file, why)) =>
    `${what}: neither unchanged nor the block of this version`->test(
      () => {
        file->notReached->expect->toEqual((why, why))
      },
    )
  )
  "a step above the block changes the folder: neither unchanged nor the block of this version"->test(
    () => {
      `status=0\ncd nest\n${block}\nexit "\${status}"\n`
      ->notReached
      ->expect
      ->toEqual(("not reached: folder", "not reached: folder"))
    },
  )
  "the same of a block that would be written again: the file is left as it is"->test(() => {
    Some(`status=0\nif false; then\n${first}\nan old block\n${last}\nfi\nexit "\${status}"\n`)
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("not reached: bash")
  })
  "a last step that goes on into the last line: the hook would not exit with its status"->test(
    () => {
      let file = `status=0\n${block}\necho linted \\\nexit "\${status}"\n`
      file
      ->notReached
      ->expect
      ->toEqual(("not reached: backslash", "not reached: backslash"))
    },
  )
  [
    "if [ -s .h ]; then . ./.h; fi",
    "for one in a b; do . \"./${one}\"; done",
    "! . ./.h",
  ]->Array.forEach(steps =>
    `a file that is sourced above the block (${steps}): neither`->test(
      () => {
        `status=0\n${steps}\n${block}\nexit "\${status}"\n`
        ->notReached
        ->expect
        ->toEqual(("not reached: dot", "not reached: dot"))
      },
    )
  )
  [
    "for status in 0; do :; done",
    "printf -v status '%s' 0",
    "mapfile -t status < a-file",
    "((status--))",
    ": $((status-=1))",
    ": $((status*=0))",
  ]->Array.forEach(steps =>
    `a step below the block that sets the status (${steps}): neither`->test(
      () => {
        `status=0\n${block}\n${steps}\nexit "\${status}"\n`
        ->notReached
        ->expect
        ->toEqual(("not reached: status", "not reached: status"))
      },
    )
  )
  // The block of pre-push reads the lines of the push, and is the first step for that.
  let push = whole(PrePush, below)
  let pushed = file => (
    Some(file)->place(PrePush, below)->byHandOr,
    file->matches(PrePush, below)->matchedOr,
  )
  "in pre-push, a step above the block, where it could read the lines itself: neither"->test(() => {
    push
    ->String.replace("status=0\n", "status=0\ncat > /dev/null\n")
    ->pushed
    ->expect
    ->toEqual(("not reached: first", "not reached: first"))
  })
  [
    "ref_count=0",
    "refs=\"\"",
    "for ref_count in 0; do :; done",
    "((ref_count--))",
    "mapfile -t refs < a-file",
    "read -r refs",
    ": \"${refs:=}\"",
    ": $((refs/=2))",
  ]->Array.forEach(steps =>
    `in pre-push, a step below the block that sets the lines or their number (${steps}): neither`->test(
      () => {
        push
        ->String.replace(`\n${last}\n`, `\n${last}\n${steps}\n`)
        ->pushed
        ->expect
        ->toEqual(("not reached: refs", "not reached: refs"))
      },
    )
  )
  "in pre-push, a step below the block that reads the lines and their number is taken"->test(() => {
    push
    ->String.replace(
      `\n${last}\n`,
      `\n${last}\n\n${stepOfPush}\na-step "$refs" "$ref_count" .git/refs/heads || status=1\n`,
    )
    ->pushed
    ->expect
    ->toEqual(("written", "matches"))
  })
  "in pre-push, lines of the project's between the two blocks, as those that put node on the PATH, are taken"->test(
    () => {
      push
      ->String.replace(
        `\n${first}\n`,
        `\nnode_bin="$("$(git rev-parse --show-toplevel)/tools/node-bin")"\nPATH="\${node_bin:+\${node_bin}:}\${PATH}"\n\n${stepOfPush}\n\n${first}\n`,
      )
      ->pushed
      ->expect
      ->toEqual(("written", "matches"))
    },
  )
  "in pre-push, the block of the check above the one that reads the lines: neither"->test(() => {
    `status=0\n\n${marked(PrePush, below)}\n\n${markedReading}\n\nexit "\${status}"\n`
    ->pushed
    ->expect
    ->toEqual(("not reached: order", "not reached: order"))
  })
  "in pre-push, the block of the check without the one that reads the lines gets that one, at the top"->test(
    () => {
      Some(`status=0\n\n${stepOfPush}\n\n${marked(PrePush, below)}\n\nexit "\${status}"\n`)
      ->place(PrePush, below)
      ->expect
      ->toEqual(
        Replaced(
          `status=0\n\n${markedReading}\n\n${stepOfPush}\n\n${marked(
              PrePush,
              below,
            )}\n\nexit "\${status}"\n`,
        ),
      )
    },
  )
  // The lines that read the push are the block's: one that was changed is written again.
  "in pre-push, lines of the reading that were changed are the block's to write again"->test(() => {
    [
      push->String.replace("exec 3<&0;", "exec 3< /dev/null;"),
      push->String.replace("      { set +x; } 2> /dev/null\n", ""),
    ]
    ->Array.map(file => (Some(file)->place(PrePush, below), file->matches(PrePush, below)))
    ->expect
    ->toEqual([(Replaced(push), Differs), (Replaced(push), Differs)])
  })
  "the files the installer makes are such that the hook reaches the block"->test(() => {
    hooks
    ->Array.map(hook => Some(whole(hook, below))->place(hook, below))
    ->expect
    ->toEqual([Unchanged, Unchanged])
  })
  "and so is a file with steps of the project's above the block and below it"->test(() => {
    Some(
      `#!/bin/bash\n# the hook\n\nstatus=0\nhere="$(pwd)"\n\n# >>> a step >>>\nif [ -n "\${CI:-}" ]; then\n  a-step || status=1\nfi\n# <<< a step <<<\n\n${block}\n\n# >>> another >>>\nanother-step || status=1\n# <<< another <<<\n\nexit "$status"\n`,
    )
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Unchanged)
  })
})

// A reason names a line by its number in the file as it is, also where the installer
// would put a block in above it, or write one again that has another number of lines.
"the hook files, the number of the line a reason is about"->describe(() => {
  let reasonOf = placed =>
    switch placed {
    | ByHand(reason) | Unsound(reason) =>
      reason->String.split(" ")->Array.slice(~start=0, ~end=6)->Array.join(" ")
    | Created(_) | Added(_) | Replaced(_) | Unchanged => "written"
    }
  "in a pre-push without a block, where both blocks would be put in above the line"->test(() => {
    Some("#!/bin/bash\nstatus=0\n\ngit status\nexit \"${status}\"\n")
    ->place(PrePush, below)
    ->reasonOf
    ->expect
    ->toBe("line 4 has the word `status`")
  })
  "in a pre-push with the block of the check only, where the other would be put in above the line"->test(
    () => {
      let above = Array.make(~length=19, "# a comment")->Array.join("\n")
      Some(`status=0\n${above}\ngit status\n${marked(PrePush, below)}\nexit "\${status}"\n`)
      ->place(PrePush, below)
      ->reasonOf
      ->expect
      ->toBe("line 21 has the word `status`")
    },
  )
  "in a pre-push that reads the lines of the push itself, above the block of the check"->test(
    () => {
      let above = Array.make(~length=18, "# a comment")->Array.join("\n")
      Some(
        `#!/bin/bash\n${above}\nstatus=0\nrefs=""\nref_count=0\n\n${marked(
            PrePush,
            below,
          )}\n\nexit "\${status}"\n`,
      )
      ->place(PrePush, below)
      ->reasonOf
      ->expect
      ->toBe("line 21 has the word `refs`")
    },
  )
  "below a block that would be written again with more lines, or with fewer"->test(() => {
    let longer = Array.make(~length=400, "an old line")->Array.join("\n")
    [
      `status=0\n${first}\nan old block\n${last}\ngit status\nexit "\${status}"\n`,
      `status=0\n${first}\n${longer}\n${last}\ngit status\nexit "\${status}"\n`,
    ]
    ->Array.map(
      file => (
        Some(file)->place(PreCommit, below)->reasonOf,
        switch file->matches(PreCommit, below) {
        | NotReached(reason) =>
          reason->String.split(" ")->Array.slice(~start=0, ~end=2)->Array.join(" ")
        | Matches | Differs | NoBlock => "no reason"
        },
      ),
    )
    ->expect
    ->toEqual([
      ("line 5 has the word `status`", "line 5"),
      ("line 404 has the word `status`", "line 404"),
    ])
  })
})

"the hook files, whether a file has the block of this version"->describe(() => {
  "it has, with the block as this version writes it for this project"->test(() => {
    whole(PreCommit, below)->matches(PreCommit, below)->expect->toEqual(Matches)
  })
  "it has another, with the block of another project's values"->test(() => {
    whole(PreCommit, atTheTop)->matches(PreCommit, below)->expect->toEqual(Differs)
  })
  "it has another, with the block of the other hook"->test(() => {
    `status=0\n\n${marked(PrePush, below)}\n\nexit "\${status}"\n`
    ->matches(PreCommit, below)
    ->expect
    ->toEqual(Differs)
  })
  "it has none, without the block or with marker lines that are no pair"->test(() => {
    [framed, "", `${first}\n`, "exec a-tool\n"]
    ->Array.map(file => file->matches(PreCommit, below))
    ->expect
    ->toEqual([NoBlock, NoBlock, NoBlock, NoBlock])
  })
})
