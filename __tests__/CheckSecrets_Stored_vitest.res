// The commits as git has stored them, read out of what `git cat-file --batch` writes
// (CheckSecrets_Stored), with made-up commits fed in pieces cut where the test says: who
// made a commit and its message are searched, its ids and its other lines are not.
open Vitest
open Expect

let secret = "made-up-secret-0123456789"

// Made-up ids, each a value that is looked for in the tests of what is not searched.
let commitId = "1111111111111111111111111111111111111111"
let treeId = "2222222222222222222222222222222222222222"
let parentId = "3333333333333333333333333333333333333333"

// A commit as it is stored: its lines before the message, an empty line, the message.
let commit = (~more=[], message) =>
  [
    `tree ${treeId}`,
    `parent ${parentId}`,
    "author A Person <person@example.invalid> 1735000000 +0000",
    "committer Another Person <another@example.invalid> 1735000000 +0000",
  ]
  ->Array.concat(more)
  ->Array.concat(["", message])
  ->Array.join("\n")

// What git writes for these commits: for each a line with its id, its kind and its size,
// the commit, and a line end.
let written = commits =>
  commits
  ->Array.map(commit =>
    `${commitId} commit ${commit
      ->NodeJs.Buffer.fromString
      ->NodeJs.Buffer.length
      ->Int.toString}\n${commit}\n`
  )
  ->Array.join("")
  ->NodeJs.Buffer.fromString

// Whether one of these values is found in the output, fed in pieces of this many bytes;
// and whether the output was a row of whole commits.
let read = (output, ~values=[secret], ~size=4096) => {
  let search = CheckSecrets_Searcher.make(values)
  let stored = CheckSecrets_Stored.make(search)
  let length = output->NodeJs.Buffer.length
  Array.fromInitializer(~length=(length + size - 1) / size, index =>
    index * size
  )->Array.forEach(start =>
    stored.reader.feed(
      output->NodeJs.Buffer.subarray(~start, ~end_=Math.Int.min(length, start + size)),
    )
  )
  (search.hit(), stored.whole())
}

let found = (output, ~values=[secret], ~size=4096) => {
  let (hit, _) = output->read(~values, ~size)
  hit
}

"check-secrets, what is searched of a stored commit"->describe(() => {
  "its message"->test(() => {
    [commit(`a change\n\nthe key is ${secret} today\n`)]->written->found->expect->toBe(true)
  })
  "a message without a line end after it"->test(() => {
    [commit(`the key is ${secret}`)]->written->found->expect->toBe(true)
  })
  "a value of several lines in the message, as it stands"->test(() => {
    [commit(`a change\n\nmade-up-first-line\nmade-up-second-line\n`)]
    ->written
    ->found(~values=["made-up-first-line\nmade-up-second-line"])
    ->expect
    ->toBe(true)
  })
  "the bytes of a message after a NUL byte"->test(() => {
    [commit(`a change\u0000 and the key ${secret}\n`)]->written->found->expect->toBe(true)
  })
  "the name of its author"->test(() => {
    [commit("a change\n")]->written->found(~values=["A Person"])->expect->toBe(true)
  })
  "the address of its committer"->test(() => {
    [commit("a change\n")]
    ->written
    ->found(~values=["another@example.invalid"])
    ->expect
    ->toBe(true)
  })
  "the message of the second of two commits"->test(() => {
    [commit("a change\n"), commit(`the key is ${secret} today\n`)]
    ->written
    ->found
    ->expect
    ->toBe(true)
  })
  [1, 2, 7, 64]->Array.forEach(size =>
    `the same in pieces of ${size->Int.toString} bytes`->test(
      () => {
        [commit("a change\n"), commit(`the key is ${secret} today\n`)]
        ->written
        ->found(~size)
        ->expect
        ->toBe(true)
      },
    )
  )
})

"check-secrets, what is not searched of a stored commit"->describe(() => {
  let plain = () => [commit("a change\n")]->written
  "its own id"->test(() => {
    plain()->found(~values=[commitId])->expect->toBe(false)
  })
  "the id of its tree"->test(() => {
    plain()->found(~values=[treeId])->expect->toBe(false)
  })
  "the id of its parent"->test(() => {
    plain()->found(~values=[parentId])->expect->toBe(false)
  })
  "the id of its parent, in pieces of one byte"->test(() => {
    plain()->found(~values=[parentId], ~size=1)->expect->toBe(false)
  })
  "the time it was made at"->test(() => {
    plain()->found(~values=["1735000000"])->expect->toBe(false)
  })
  "a signature, which goes over several lines"->test(() => {
    [
      commit(
        ~more=[
          "gpgsig -----BEGIN MADE-UP SIGNATURE-----",
          " ",
          ` a line of it: ${secret}`,
          " -----END MADE-UP SIGNATURE-----",
        ],
        "a change\n",
      ),
    ]
    ->written
    ->found
    ->expect
    ->toBe(false)
  })
  "the encoding it names"->test(() => {
    [commit(~more=["encoding ISO-8859-15"], "a change\n")]
    ->written
    ->found(~values=["ISO-8859-15"])
    ->expect
    ->toBe(false)
  })
  "a value made up of the end of one commit and the start of the next"->test(() => {
    [commit("a change\nauthor A"), commit("another\n")]
    ->written
    ->found(~values=["author A\nauthor A Person"])
    ->expect
    ->toBe(false)
  })
})

"check-secrets, whether the stored commits were read whole"->describe(() => {
  let whole = (output, ~size=4096) => {
    let (_, whole) = output->read(~size)
    whole
  }
  "a row of commits to its end"->test(() => {
    [commit("a change\n"), commit("another\n")]->written->whole->expect->toBe(true)
  })
  "the same in pieces of one byte"->test(() => {
    [commit("a change\n"), commit("")]->written->whole(~size=1)->expect->toBe(true)
  })
  "no output at all"->test(() => {
    NodeJs.Buffer.alloc(0)->whole->expect->toBe(true)
  })
  "not an output that ends inside a commit"->test(() => {
    let output = [commit(`the key is ${secret} today\n`)]->written
    output
    ->NodeJs.Buffer.subarray(~start=0, ~end_=output->NodeJs.Buffer.length - 10)
    ->whole
    ->expect
    ->toBe(false)
  })
  "not an output that says a commit is missing"->test(() => {
    `${commitId} missing\n`->NodeJs.Buffer.fromString->whole->expect->toBe(false)
  })
  "not an output with another thing than a commit in it"->test(() => {
    `${commitId} blob 6\nabcde\n\n`->NodeJs.Buffer.fromString->whole->expect->toBe(false)
  })
})
