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
    ("here-document", "here-document"),
    ("sets `status`", "status"),
    ("sets `refs`", "refs"),
    ("ends with a backslash", "backslash"),
    ("bash does not read", "bash"),
    ("does not read the lines git gives", "reading"),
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

// A hook file of the frame with one step of the project's own, and no block.
let framed = "#!/bin/bash\n\nstatus=0\n\n# >>> a step >>>\na-step || status=1\n# <<< a step <<<\n\nexit \"${status}\"\n"

// The same frame of a pre-push hook: it reads the lines of the push before its steps.
let framedPush = `#!/bin/bash\n\nstatus=0\n${reads->Array.join("\n")}\n\nexit "\${status}"\n`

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
  "the frame of pre-push reads the lines of the push once, before the block"->test(() => {
    whole(PrePush, below)
    ->String.includes(`\nstatus=0\n${reads->Array.join("\n")}\n\n# >>> check-secrets >>>\n`)
    ->expect
    ->toBe(true)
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
  // A standard input can be read once: the block leaves it to the frame.
  "of pre-push reads no standard input itself"->test(() => {
    block(PrePush, below)
    ->Array.some(line => /\bread\b -|<&0|\bcat\b/->RegExp.test(line))
    ->expect
    ->toBe(false)
  })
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
  "has no exit, no exec and no here-document"->test(() => {
    hooks
    ->Array.flatMap(hook => block(hook, below))
    ->Array.filter(line => !(line->String.startsWith("#")))
    ->Array.filter(line => /(^|[;&|]\s*)\s*(exit|exec)\b|<</->RegExp.test(line))
    ->expect
    ->toEqual([])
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
    ->Array.flatMap(hook => block(hook, below))
    ->Array.filterMap(
      line =>
        switch line->String.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)=/) {
        | Some([_, Some(name)]) => Some(name)
        | _ => None
        },
    )
    ->Array.filter(name => !(name->String.startsWith("check_secrets_")) && name != "status")
    ->expect
    ->toEqual([])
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
  "of pre-push gets the block when it reads the lines of the push as the block needs them"->test(
    () => {
      Some(framedPush)
      ->place(PrePush, below)
      ->expect
      ->toEqual(
        Added(
          `#!/bin/bash\n\nstatus=0\n${reads->Array.join("\n")}\n\n${marked(
              PrePush,
              below,
            )}\n\nexit "\${status}"\n`,
        ),
      )
    },
  )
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
  "a pre-push file of the frame that does not read the lines of the push is not written"->test(
    () => {
      Some(framed)
      ->place(PrePush, below)
      ->expect
      ->toEqual(
        ByHand(
          "it does not read the lines git gives for the refs of the push as the block needs them: once, right below `status=0` and above the block, into `refs` and `ref_count`, with the lines this version writes for it",
        ),
      )
    },
  )
  "nor is one that reads them otherwise, after its steps, or after a step"->test(() => {
    [
      framedPush->String.replace("exec 3<&0;", "exec 3< /dev/null;"),
      `status=0\n\nexit "\${status}"\n${reads->Array.join("\n")}\n`,
      `${reads->Array.join("\n")}\nstatus=0\n\nexit "\${status}"\n`,
      framedPush->String.replace("status=0\n", "status=0\na-step || status=1\n"),
    ]
    ->Array.map(file => Some(file)->place(PrePush, below)->byHand)
    ->expect
    ->toEqual(["by hand", "by hand", "by hand", "by hand"])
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
  // A file of the frame with these lines as its steps.
  let having = steps => `#!/bin/bash\nstatus=0\n${steps}\nexit "\${status}"\n`
  [
    ("an exit under a condition", `if [ -n "\${SKIP:-}" ]; then exit 0; fi`),
    ("an exit after a test", `[ -z "\${CI:-}" ] || exit 0`),
    ("an exec", "exec a-tool run pre-commit"),
    ("an exec under a condition", "if command -v a-tool > /dev/null; then exec a-tool; fi"),
    ("a function that returns", "a_step() { a-tool || return 1; }\na_step || status=1"),
    ("a file that is sourced", ". ./tools/steps.sh"),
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
  "the line is told by its number"->test(() => {
    Some(having("a-step || status=1\n\n# a comment\nanother-step || exit 3"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(ByHand(`line 6 ${ended}`))
  })
  "with a here-document, which could take the block for its text, it is not put in"->test(() => {
    Some(having("cat << EOF\ntext"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(ByHand("line 3 has a here-document, which can take the lines below it for its text"))
  })
  [
    ("back to 0", "a-step || status=0"),
    ("to what a command ended with", "a-step\nstatus=$?"),
    ("by a count", "a-step || status+=1"),
    ("by reading it", "read -r status < a-file"),
    ("by taking it away", "unset status"),
  ]->Array.forEach(((how, steps)) =>
    `with a step that sets the status ${how}, it is not put in`->test(
      () => {
        Some(having(steps))->place(PreCommit, below)->byHandOr->expect->toBe("by hand: status")
      },
    )
  )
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
  "the same of a block that would be written again: the file is left as it is"->test(() => {
    Some(`status=0\nif false; then\n${first}\nan old block\n${last}\nfi\nexit "\${status}"\n`)
    ->place(PreCommit, below)
    ->byHandOr
    ->expect
    ->toBe("not reached: bash")
  })
  // The block of pre-push depends on the lines of the frame that read the refs.
  let push = whole(PrePush, below)
  [
    ("the lines are read from elsewhere", push->String.replace("exec 3<&0;", "exec 3< /dev/null;")),
    (
      "the lines that read them stand below the block",
      `status=0\n\n${marked(PrePush, below)}\n${reads->Array.join("\n")}\n\nexit "\${status}"\n`,
    ),
    (
      "a step stands between the status and the reading, where it could read the lines itself",
      push->String.replace("status=0\n", "status=0\ncat > /dev/null\n"),
    ),
    ("one of the lines is gone", push->String.replace("  exec 3<&-\n", "")),
  ]->Array.forEach(((what, file)) =>
    `in pre-push, ${what}: neither unchanged nor the block of this version`->test(
      () => {
        (Some(file)->place(PrePush, below)->byHandOr, file->matches(PrePush, below)->matchedOr)
        ->expect
        ->toEqual(("not reached: reading", "not reached: reading"))
      },
    )
  )
  "in pre-push, a step that sets the number of the lines: neither"->test(() => {
    let file = push->String.replace(`\n${first}\n`, `\nref_count=0\n${first}\n`)
    (Some(file)->place(PrePush, below)->byHandOr, file->matches(PrePush, below)->matchedOr)
    ->expect
    ->toEqual(("not reached: refs", "not reached: refs"))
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
