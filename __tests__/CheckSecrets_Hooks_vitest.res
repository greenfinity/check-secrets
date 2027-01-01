// The command for git hooks, bin/check-secrets-hook, and the hook files that
// `check-secrets install-hooks` writes to run it, tried through git: commits and pushes
// in temporary repositories, with made-up values in made-up env files. The cases are a
// script of bash, __tests__/hooks/test-hooks, since what they test is one, and they are
// run here once with each bash the system has: the test, the hook files and the command
// all run with that bash then. A system has two where its own, /bin/bash, is an old one
// (3.2 on macOS) and a newer one stands before it on the PATH. The script's header says
// what the cases are; it can be run by itself too.
//
// The runs start when this file is loaded, side by side, and each case here waits for
// its run: a run takes about a minute.
open Vitest
open Expect

let root = NodeJs.Process.process->NodeJs.Process.cwd

let cases = `${root}/__tests__/hooks/test-hooks`

let variables = NodeJs.Process.process->NodeJs.Process.env

// The first bash on the PATH, and the system's own: each once, by the file it is.
let bashes =
  variables
  ->Dict.get("PATH")
  ->Option.getOr("")
  ->String.split(":")
  ->Array.filter(folder => folder != "")
  ->Array.map(folder => `${folder}/bash`)
  ->Array.find(NodeJs.Fs.existsSync)
  ->Option.mapOr([], bash => [bash])
  ->Array.concat(["/bin/bash"])
  ->Array.filter(NodeJs.Fs.existsSync)
  ->Array.map(NodeJsGaps.Fs.realpathSync)
  ->Set.fromArray
  ->Set.toArray

afterAll(TestLib_Repository.cleanUp)

// The cases run with this bash, and with it as the bash of the PATH, which is the one
// the hook files and the command start with. A file that bash reads before a script
// (BASH_ENV) could set another PATH, and is not given.
let ran = bash => {
  let first = TestLib_Repository.folder()
  TestLib_NodeJsGaps.Fs.symlinkSync(~target=bash, ~path=`${first}/bash`)
  Promise.make((resolve, _) => {
    let child = NodeJsGaps.ChildProcess.spawn(
      bash,
      [cases],
      {
        cwd: root,
        stdio: ["ignore", "pipe", "pipe"],
        env: variables
        ->Dict.toArray
        ->Array.filter(((name, _)) => name != "BASH_ENV" && name != "PATH")
        ->Array.concat([("PATH", `${first}:${variables->Dict.get("PATH")->Option.getOr("")}`)])
        ->Dict.fromArray,
      },
    )
    let said = ref("")
    let heard = stream =>
      stream->Option.forEach(stream =>
        stream
        ->NodeJs.Stream.Readable.onData(
          piece => said := said.contents ++ piece->NodeJs.Buffer.toString,
        )
        ->ignore
      )
    child->NodeJs.ChildProcess.stdout->heard
    child->NodeJs.ChildProcess.stderr->heard
    child->NodeJs.ChildProcess.onError(_ => resolve((None, said.contents)))->ignore
    child
    ->NodeJs.ChildProcess.onClose(status =>
      resolve((status->Nullable.make->Nullable.toOption, said.contents))
    )
    ->ignore
  })
}

let runs = bashes->Array.map(bash => (bash, bash->ran))

// What a run said of its cases: those that failed, with what was expected of each, and
// the last line, which counts them.
let failed = said => {
  let lines = said->String.trim->String.split("\n")
  (
    lines->Array.filter(line => line->String.startsWith("FAIL") || line->String.startsWith("  ")),
    lines
    ->Array.at(-1)
    ->Option.getOr("")
    ->String.replaceRegExp(/^[1-9][0-9]* passed/, "all passed"),
  )
}

"the command for git hooks and the hook files of the installer, through git"->describe(() => {
  "the system has a bash to run them with"->test(() => {
    (bashes->Array.length > 0)->expect->toBe(true)
  })
  runs->Array.forEach(((bash, ran)) =>
    `every case of __tests__/hooks/test-hooks passes with ${bash}`->testPromise(
      ~timeout=900_000,
      async () => {
        let (status, said) = await ran
        (status, said->failed)->expect->toEqual((Some(0), ([], "all passed, 0 failed")))
      },
    )
  )
})
