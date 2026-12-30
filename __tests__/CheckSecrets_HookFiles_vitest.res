// The hook files as texts: the block `check-secrets install-hooks` writes, the file it
// makes where there is none, and where the block goes in a file that is there
// (CheckSecrets_HookFiles). No file is read or written here, and no hook runs: what a
// commit and a push do through these texts is in __tests__/hooks/test-hooks.
open Vitest
open Expect
open CheckSecrets_HookFiles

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
  "of pre-commit runs the command for the staged changes, and refuses by the status"->test(() => {
    block(PreCommit, below)
    ->Array.filter(line => line->String.includes("\"${check_secrets_hook}\" --in"))
    ->expect
    ->toEqual([
      "  \"${check_secrets_hook}\" --in \"${check_secrets_folder}\" --node-hint \"${check_secrets_node}\" --install-hint \"${check_secrets_install}\" --staged || status=1",
    ])
  })
  "of pre-push gives the command the lines the frame read, their number, and git's two arguments"->test(
    () => {
      block(PrePush, below)
      ->Array.filter(line => line->String.includes("\"${check_secrets_hook}\" --in"))
      ->expect
      ->toEqual([
        "  printf '%s' \"${refs-}\" | \"${check_secrets_hook}\" --in \"${check_secrets_folder}\" --node-hint \"${check_secrets_node}\" --install-hint \"${check_secrets_install}\" --pushed \"${1:-}\" \"${2:-}\" \"${ref_count}\" || status=1",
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
    Some(whole(PreCommit, below)->String.replace("--staged || status=1", "--staged || true"))
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Replaced(whole(PreCommit, below)))
  })
  // The frame around a block that is there is the project's: it is not asked for.
  "gets it written again whatever the lines around the block are"->test(() => {
    Some(`${first}\nan old block\n${last}\nexec something-else`)
    ->place(PreCommit, below)
    ->expect
    ->toEqual(Replaced(`${marked(PreCommit, below)}\nexec something-else`))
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
          "it does not read the lines git gives for the refs of the push as the block needs them: once, before its steps, into `refs` and `ref_count`",
        ),
      )
    },
  )
  "nor is one that reads them otherwise, or after its steps"->test(() => {
    [
      framedPush->String.replace("    ref_count=$((ref_count + 1))\n", "    ref_count=1\n"),
      `status=0\n\nexit "\${status}"\n${reads->Array.join("\n")}\n`,
      `${reads->Array.join("\n")}\nstatus=0\n\nexit "\${status}"\n`,
    ]
    ->Array.map(file => Some(file)->place(PrePush, below)->byHand)
    ->expect
    ->toEqual(["by hand", "by hand", "by hand"])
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

"the hook files, whether a file has the block of this version"->describe(() => {
  "it has, with the block as this version writes it for this project"->test(() => {
    whole(PreCommit, below)->matches(PreCommit, below)->expect->toEqual(Matches)
  })
  "it has another, with the block of another project's values"->test(() => {
    whole(PreCommit, atTheTop)->matches(PreCommit, below)->expect->toEqual(Differs)
  })
  "it has another, with the block of the other hook"->test(() => {
    whole(PrePush, below)->matches(PreCommit, below)->expect->toEqual(Differs)
  })
  "it has none, without the block or with marker lines that are no pair"->test(() => {
    [framed, "", `${first}\n`, "exec a-tool\n"]
    ->Array.map(file => file->matches(PreCommit, below))
    ->expect
    ->toEqual([NoBlock, NoBlock, NoBlock, NoBlock])
  })
})
