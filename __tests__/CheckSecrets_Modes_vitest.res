// The names of the tracked files, as `git ls-files -z` writes them and --tree reads them:
// bytes, which are not always valid UTF-8. What the modes find in repositories is in
// CheckSecrets_vitest.
open Vitest
open Expect

// What git writes for these names: each with a NUL byte after it.
let listed = names =>
  names->Array.flatMap(name => [name, NodeJs.Buffer.alloc(1)])->NodeJs.Buffer.concat

// A name with two bytes that are no UTF-8 in it.
let odd = NodeJs.Buffer.concat([
  "made-up-"->NodeJs.Buffer.fromString,
  NodeJs.Buffer.fromArray([0xff, 0xfe]),
  ".txt"->NodeJs.Buffer.fromString,
])

"check-secrets --tree, the names of the tracked files"->describe(() => {
  let names = CheckSecrets_Modes.names
  let texts = listed => listed->names->Array.map(name => name->NodeJs.Buffer.toString)
  "each name of the list"->test(() => {
    ["README.md", "src/a b.js", "n\u00e9v.txt"]
    ->Array.map(name => name->NodeJs.Buffer.fromString)
    ->listed
    ->texts
    ->expect
    ->toEqual(["README.md", "src/a b.js", "n\u00e9v.txt"])
  })
  "none of an empty list"->test(() => {
    NodeJs.Buffer.alloc(0)->names->expect->toEqual([])
  })
  "a name that is not valid UTF-8 keeps its bytes"->test(() => {
    ["README.md"->NodeJs.Buffer.fromString, odd]
    ->listed
    ->names
    ->Array.map(name => name->NodeJs.Buffer.equals(odd))
    ->expect
    ->toEqual([false, true])
  })
  // A repository of many files: the list is read in one pass, which takes a moment. A
  // pass for each name takes the better part of a minute for as many.
  "three hundred thousand names, in less than five seconds"->test(() => {
    let listed =
      Array.fromInitializer(
        ~length=300000,
        index => `packages/a-folder/file-${index->Int.toString}.txt`->NodeJs.Buffer.fromString,
      )->listed
    let start = Date.now()
    let count = listed->names->Array.length
    (count, Date.now() -. start < 5000.)->expect->toEqual((300000, true))
  })
  // Read as text, the two bytes become two other characters, and the name that of no
  // file: this is what the bytes are kept for.
  "as text that name is another one"->test(() => {
    odd
    ->NodeJs.Buffer.toString
    ->NodeJs.Buffer.fromString
    ->NodeJs.Buffer.equals(odd)
    ->expect
    ->toBe(false)
  })
})
