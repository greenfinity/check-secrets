// The check as a package: what a release packs and what it must not, the executable, what
// the compiled files import, and what git keeps out of this repository. The tests run
// from the repository root, after a build; they need git, and nothing of the user's git
// configuration.
open Vitest
open Expect

let root = NodeJs.Process.process->NodeJs.Process.cwd

let read = path => path->NodeJs.Fs.readFileSync->NodeJs.Buffer.toString

let manifest = switch `${root}/package.json`->read->JSON.parseOrThrow {
| Object(manifest) => manifest
| _ => Dict.make()
}

let inside = (fields: dict<JSON.t>, name) =>
  switch fields->Dict.get(name) {
  | Some(Object(fields)) => fields
  | _ => Dict.make()
  }

// The names in a folder of the repository that end so, without that ending, sorted.
let named = (folder, ending) =>
  `${root}/${folder}`
  ->NodeJs.Fs.readdirSync
  ->Array.filter(name => name->String.endsWith(ending))
  ->Array.map(name => name->String.slice(~start=0, ~end=-(ending->String.length)))
  ->Array.toSorted(String.compare)

// The paths among these that git's ignore rules name, as the rules stand: whether a file
// is tracked already is not looked at.
let ignored = paths => {
  let result = NodeJs.ChildProcess.spawnSync(
    "git",
    ["check-ignore", "--no-index", "--"]->Array.concat(paths),
    {
      cwd: root,
      env: Dict.fromArray([
        ("PATH", NodeJs.Process.process->NodeJs.Process.env->Dict.get("PATH")->Option.getOr("")),
        ("HOME", NodeJs.Os.tmpdir()),
        ("GIT_CONFIG_GLOBAL", "/dev/null"),
        ("GIT_CONFIG_NOSYSTEM", "1"),
      ]),
    },
  )
  // git ends with 1 when it names no path, and with more when it failed.
  switch result.status->Nullable.make->Nullable.toOption {
  | Some(0) | Some(1) =>
    result.stdout
    ->NodeJs.Buffer.toString
    ->String.split("\n")
    ->Array.filter(line => line != "")
    ->Array.toSorted(String.compare)
  | _ => JsError.throwWithMessage(`git check-ignore: ${result.stderr->NodeJs.Buffer.toString}`)
  }
}

let command = "bin/check-secrets.mjs"

// The command for git hooks, a script of bash.
let hookCommand = "bin/check-secrets-hook"

"the package"->describe(() => {
  "provides two executables: check-secrets, and check-secrets-hook for git hooks"->test(() => {
    (manifest->Dict.get("bin"), manifest->Dict.get("name"))
    ->expect
    ->toEqual((
      Some(
        JSON.Encode.object(
          Dict.fromArray([
            ("check-secrets", JSON.Encode.string(`./${command}`)),
            ("check-secrets-hook", JSON.Encode.string(`./${hookCommand}`)),
          ]),
        ),
      ),
      Some(JSON.Encode.string("@greenfinity/check-secrets")),
    ))
  })
  "whose file starts a script of node, and is executable"->test(() => {
    (
      `${root}/${command}`->read->String.startsWith("#!/usr/bin/env node\n"),
      NodeJs.Fs.lstatSync(#String(`${root}/${command}`)).mode->Int.bitwiseAnd(0o111) != 0,
    )
    ->expect
    ->toEqual((true, true))
  })
  "the one for git hooks starts a script of bash, and is executable"->test(() => {
    (
      `${root}/${hookCommand}`->read->String.startsWith("#!/usr/bin/env bash\n"),
      NodeJs.Fs.lstatSync(#String(`${root}/${hookCommand}`)).mode->Int.bitwiseAnd(0o111) != 0,
    )
    ->expect
    ->toEqual((true, true))
  })
  // The hook files look for it under this name, where a package manager links the
  // commands of a package.
  "the installer looks for the one for git hooks under the name the package gives it"->test(() => {
    CheckSecrets_InstallHooks.command->expect->toBe("node_modules/.bin/check-secrets-hook")
  })
  // The command has to load where the check cannot, to say that it could not look.
  "whose file imports modules of Node only"->test(() => {
    `${root}/${command}`
    ->read
    ->String.match(/from "[^"]+"/g)
    ->Option.getOr([])
    ->Array.filterMap(found => found)
    ->expect
    ->toEqual([`from "node:child_process"`, `from "node:fs"`, `from "node:url"`])
  })
  "ships the executable, the sources with their compiled files, and the changelog"->test(() => {
    manifest
    ->Dict.get("files")
    ->expect
    ->toEqual(
      Some(
        JSON.Encode.array([
          JSON.Encode.string("bin"),
          JSON.Encode.string("src"),
          JSON.Encode.string("HISTORY.md"),
        ]),
      ),
    )
  })
  "is published to the one registry its scope is mapped to"->test(() => {
    (manifest->inside("publishConfig")->Dict.get("registry"), manifest->Dict.get("private"))
    ->expect
    ->toEqual((Some(JSON.Encode.string("https://npm.greenfinity.hu")), None))
  })
  "depends on the ReScript runtime and on nothing else"->test(() => {
    manifest->inside("dependencies")->Dict.keysToArray->expect->toEqual(["@rescript/runtime"])
  })
  // An install gives a module the packages its own package declares: one that is merely
  // there in a node_modules folder cannot be relied on.
  "declares the package of every bare import of its compiled files"->test(() => {
    let declared = manifest->inside("dependencies")->Dict.keysToArray
    "src"
    ->named(".res.mjs")
    ->Array.flatMap(
      name =>
        `${root}/src/${name}.res.mjs`
        ->read
        ->String.match(/from "[^"]+"/g)
        ->Option.getOr([])
        ->Array.filterMap(found => found)
        ->Array.map(found => found->String.slice(~start=6, ~end=-1)),
    )
    ->Array.filter(from => !(from->String.startsWith(".") || from->String.startsWith("node:")))
    ->Array.map(
      from =>
        from
        ->String.split("/")
        ->Array.slice(~start=0, ~end=from->String.startsWith("@") ? 2 : 1)
        ->Array.join("/"),
    )
    ->Array.filter(name => !(declared->Array.includes(name)))
    ->Set.fromArray
    ->Set.toArray
    ->expect
    ->toEqual([])
  })
  "builds before it is packed, whoever packs it"->test(() => {
    manifest
    ->inside("scripts")
    ->Dict.get("prepack")
    ->expect
    ->toEqual(Some(JSON.Encode.string("yarn build")))
  })
})

// A release packs src/ as the build left it. These cases say what can be said of the
// working tree: that the build is whole. That it is the build of these sources, a build
// says: the release makes a clean one before its tests.
"the compiled files of src/"->describe(() => {
  "has sources to speak of"->test(() => {
    ("src"->named(".res")->Array.length > 0)->expect->toBe(true)
  })
  // When this fails: yarn build; a compiled file whose source is gone is deleted by hand,
  // or by yarn rescript:clean && yarn build.
  "each source has its compiled file, and no compiled file is without its source"->test(() => {
    "src"->named(".res.mjs")->expect->toEqual("src"->named(".res"))
  })
  "the entry point the command runs is among them"->test(() => {
    "src"->named(".res.mjs")->Array.includes("CheckSecrets_Main")->expect->toBe(true)
  })
})

"what git keeps out of this repository"->describe(() => {
  "the compiled files of src/, which a release packs and no commit holds"->test(() => {
    let compiled = "src"->named(".res.mjs")->Array.map(name => `src/${name}.res.mjs`)
    compiled->ignored->expect->toEqual(compiled)
  })
  "the compiled tests"->test(() => {
    let compiled = "__tests__"->named(".res.mjs")->Array.map(name => `__tests__/${name}.res.mjs`)
    compiled->ignored->expect->toEqual(compiled)
  })
  "not the two commands, which are written by hand"->test(() => {
    [command, hookCommand]->ignored->expect->toEqual([])
  })
  "the env files the check reads"->test(() => {
    let files = [".env", ".env.development", ".env.local", ".env.test.local"]
    files->ignored->expect->toEqual(files)
  })
  "not .env.example"->test(() => {
    [".env.example"]->ignored->expect->toEqual([])
  })
})

// The two hook files of the README are there to be copied: they are the installer's own.
"the README"->describe(() => {
  "shows the two hook files as the installer makes them"->test(() => {
    let readme = `${root}/README.md`->read
    CheckSecrets_HookFiles.hooks
    ->Array.map(
      hook =>
        readme->String.includes(
          "```sh\n" ++
          CheckSecrets_HookFiles.whole(
            hook,
            {folder: "", node: "", install: "npm install"},
          ) ++ "```\n",
        ),
    )
    ->expect
    ->toEqual([true, true])
  })
})

// What the README gives a project to write into its hook file has to be what the
// installer takes.
"the README, the two lines that take the folder of node from a script of the project's"->describe(
  () => {
    let readme = `${root}/README.md`->read
    let lines = [
      `node_bin="$("$(git rev-parse --show-toplevel)/tools/node-bin")"`,
      `PATH="\${node_bin:+\${node_bin}:}\${PATH}"`,
    ]
    "are in it"->test(() => {
      readme
      ->String.includes(lines->Array.map(line => `   ${line}\n`)->Array.join(""))
      ->expect
      ->toBe(true)
    })
    // nvm looks for the .nvmrc from the folder it is run in, and a hook runs at the top
    // of the repository: the script goes into the folder of the project first.
    "the script they run changes into the folder of the project before it loads node"->test(() => {
      readme
      ->String.includes(`   cd "$(dirname "\${BASH_SOURCE[0]}")/.." || exit\n   . "\${NVM_DIR:-\${HOME}/.nvm}/nvm.sh" > /dev/null 2>&1 && nvm use > /dev/null 2>&1 && dirname "$(command -v node)"\n`)
      ->expect
      ->toBe(true)
    })
    "stand above the block in a hook file the installer takes, and --check answers 0 for"->test(
      () => {
        let project: CheckSecrets_HookFiles.project = {folder: "", node: "", install: "npm install"}
        let parses = CheckSecrets_InstallHooks.parses(~cwd=root, ~environment=None)
        CheckSecrets_HookFiles.hooks
        ->Array.map(
          hook =>
            CheckSecrets_HookFiles.whole(hook, project)
            ->String.replace(
              `\n${CheckSecrets_HookFiles.first}\n`,
              `\n${lines->Array.join("\n")}\n\n${CheckSecrets_HookFiles.first}\n`,
            )
            ->CheckSecrets_HookFiles.matches(hook, project, ~parses),
        )
        ->expect
        ->toEqual([Matches, Matches])
      },
    )
  },
)

"yarn check-secrets, of a checkout"->describe(() => {
  "starts the same file as the executable"->test(() => {
    manifest
    ->inside("scripts")
    ->Dict.get("check-secrets")
    ->expect
    ->toEqual(Some(JSON.Encode.string(`node ${command}`)))
  })
})
