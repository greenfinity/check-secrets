// The searches of what git shows of changes (CheckSecrets_Diff), fed with made-up diffs
// in pieces cut where the test says: a value of several lines is found in the lines of
// the new file and in those of the old one, and nowhere else; a value of one line in the
// output as it is, and not in the wider one.
open Vitest
open Expect

let first = "made-up-first-line-0123"
let second = "made-up-second-line-4567"
let third = "made-up-third-line-8901"

// A value of three lines, and one of one line.
let several = [first, second, third]->Array.join("\n")
let single = "made-up-secret-0123456789"

// Whether the search finds a value in this output, fed in these pieces.
let hitIn = pieces => {
  let search = CheckSecrets_Diff.make([single, several])
  pieces->Array.forEach(piece => search.feed(piece->NodeJs.Buffer.fromString))
  search.hit()
}

// The output cut into pieces of this many bytes.
let cut = (text, size) =>
  Array.fromInitializer(~length=(text->String.length + size - 1) / size, index =>
    text->String.slice(~start=index * size, ~end=(index + 1) * size)
  )

let header = "diff --git a/key.txt b/key.txt\nindex 1111111..2222222 100644\n--- a/key.txt\n+++ b/key.txt\n"

"check-secrets, a value of several lines in a diff"->describe(() => {
  let added = `${header}@@ -0,0 +1,3 @@\n+${first}\n+${second}\n+${third}\n`
  "is found in added lines"->test(() => {
    [added]->hitIn->expect->toBe(true)
  })
  "is found in removed lines"->test(() => {
    [`${header}@@ -1,3 +0,0 @@\n-${first}\n-${second}\n-${third}\n`]->hitIn->expect->toBe(true)
  })
  "is found in unchanged lines"->test(() => {
    [`${header}@@ -1,4 +1,4 @@\n ${first}\n ${second}\n ${third}\n-old\n+new\n`]
    ->hitIn
    ->expect
    ->toBe(true)
  })
  "is found when a change of one line made it whole, the old line between its lines"->test(() => {
    [`${header}@@ -1,3 +1,3 @@\n ${first}\n-another line\n+${second}\n ${third}\n`]
    ->hitIn
    ->expect
    ->toBe(true)
  })
  "is found when a change of one line broke it, the new line between its lines"->test(() => {
    [`${header}@@ -1,3 +1,3 @@\n ${first}\n-${second}\n+another line\n ${third}\n`]
    ->hitIn
    ->expect
    ->toBe(true)
  })
  "is found inside longer lines"->test(() => {
    [`${header}@@ -0,0 +1,3 @@\n+const key = \`${first}\n+${second}\n+${third}\`;\n`]
    ->hitIn
    ->expect
    ->toBe(true)
  })
  "is found with CRLF line ends when it is looked for with them"->test(() => {
    let search = CheckSecrets_Diff.make([`${first}\r\n${second}`])
    search.feed(`${header}@@ -0,0 +1,2 @@\n+${first}\r\n+${second}\r\n`->NodeJs.Buffer.fromString)
    search.hit()->expect->toBe(true)
  })
  // After the last line of a file without a line end git writes a line of its own, which
  // belongs to the side of the line before it: the other side goes on.
  "is found on the new side across the line that says the old file has no line end"->test(() => {
    [
      `${header}@@ -1,2 +1,3 @@\n ${first}\n-${second}\n\\ No newline at end of file\n+${second}\n+${third}\n`,
    ]
    ->hitIn
    ->expect
    ->toBe(true)
  })
  // The output arrives in pieces cut anywhere: inside a line, after a mark, before one.
  [1, 2, 3, 7, 16, 61]->Array.forEach(size =>
    `is found in pieces of ${size->Int.toString} bytes`->test(
      () => {
        added->cut(size)->hitIn->expect->toBe(true)
      },
    )
  )
  "is found when a piece ends with the mark of a line"->test(() => {
    [`${header}@@ -0,0 +1,3 @@\n+${first}\n+`, `${second}\n+${third}\n`]->hitIn->expect->toBe(true)
  })
  "is found when a piece ends with the line end before a mark"->test(() => {
    [`${header}@@ -0,0 +1,3 @@\n+${first}\n`, `+${second}\n`, `+${third}\n`]
    ->hitIn
    ->expect
    ->toBe(true)
  })
})

"check-secrets, what is no value of several lines in a diff"->describe(() => {
  "a removed line and an added one next to each other"->test(() => {
    [`${header}@@ -1,3 +1,3 @@\n ${first}\n-${second}\n+${third}\n`]->hitIn->expect->toBe(false)
  })
  "its lines with a removed line between them on the old side, and an added one on the new"->test(
    () => {
      [`${header}@@ -1,3 +1,3 @@\n ${first}\n ${second}\n-old\n+new\n ${third}\n`]
      ->hitIn
      ->expect
      ->toBe(false)
    },
  )
  "its lines in two hunks"->test(() => {
    [`${header}@@ -1,2 +1,3 @@\n ${first}\n+${second}\n@@ -10,2 +11,3 @@\n+${third}\n another\n`]
    ->hitIn
    ->expect
    ->toBe(false)
  })
  "its lines at the end of one file and the start of the next"->test(() => {
    [`${header}@@ -0,0 +1,2 @@\n+${first}\n+${second}\n${header}@@ -0,0 +1 @@\n+${third}\n`]
    ->hitIn
    ->expect
    ->toBe(false)
  })
  "its lines with an empty line of the output between them, which no line of a file is"->test(
    () => {
      [`${header}@@ -0,0 +1,3 @@\n+${first}\n+${second}\n\n+${third}\n`]->hitIn->expect->toBe(false)
    },
  )
  "its lines before and after a cut, in two outputs"->test(() => {
    let search = CheckSecrets_Diff.make([several])
    search.feed(`+${first}\n+${second}\n`->NodeJs.Buffer.fromString)
    search.cut()
    search.feed(`+${third}\n`->NodeJs.Buffer.fromString)
    search.hit()->expect->toBe(false)
  })
  "only a part of it"->test(() => {
    [`${header}@@ -0,0 +1,2 @@\n+${first}\n+${second}\n`]->hitIn->expect->toBe(false)
  })
})

// A value of one line is looked for in git's output as it is, with git's own three
// unchanged lines around a change: in the wider output it would be found far from any
// change, in a file that the change does not put it into.
"check-secrets, a value of one line and the two outputs"->describe(() => {
  let fed = (search: CheckSecrets_Searcher.t, pieces) => {
    pieces->Array.forEach(piece => search.feed(piece->NodeJs.Buffer.fromString))
    search.hit()
  }
  let searches = () => CheckSecrets_Diff.searches([single, several])
  "is found in the output as it is, in a line behind its mark"->test(() => {
    searches().whole
    ->fed([`${header}@@ -0,0 +1 @@\n+const key = "${single}";\n`])
    ->expect
    ->toBe(true)
  })
  "is found there in the header of a file, in its name"->test(() => {
    searches().whole->fed([`diff --git a/${single}.txt b/${single}.txt\n`])->expect->toBe(true)
  })
  "is found there cut in two by the end of a piece"->test(() => {
    searches().whole
    ->fed([`+const key = "made-up-sec`, `ret-0123456789";\n`])
    ->expect
    ->toBe(true)
  })
  "is not looked for in the wider output"->test(() => {
    searches().sides
    ->fed([`${header}@@ -0,0 +1 @@\n+const key = "${single}";\n`])
    ->expect
    ->toBe(false)
  })
  "a value of several lines is found in the output as it is where it has no marks, in a message"->test(
    () => {
      searches().whole
      ->fed([`A Person <person@example.invalid>\na change\n\n${several}\n\n`])
      ->expect
      ->toBe(true)
    },
  )
  "a find of either search is a find"->test(() => {
    let searches = searches()
    searches.sides->fed([`+${first}\n+${second}\n+${third}\n`])->ignore
    searches->CheckSecrets_Diff.hit->expect->toBe(true)
  })
  "nothing found is no find"->test(() => {
    let searches = searches()
    searches.whole->fed([`+${first}\n+${second}\n`])->ignore
    searches->CheckSecrets_Diff.hit->expect->toBe(false)
  })
  "git is asked for the wider output with a value of several lines"->test(() => {
    searches().wide->expect->toEqual(Some(3))
  })
  "and not without one"->test(() => {
    CheckSecrets_Diff.searches([single]).wide->expect->toEqual(None)
  })
  "the search of the wider output finds nothing without a value of several lines"->test(() => {
    CheckSecrets_Diff.make([single])
    ->fed([`+const key = "${single}";\n`])
    ->expect
    ->toBe(false)
  })
})

"check-secrets, the unchanged lines git is asked to show around a change"->describe(() => {
  "git's own three for values of one line"->test(() => {
    [single]->CheckSecrets_Diff.context->expect->toBe(3)
  })
  "three for a value of up to four lines"->test(() => {
    [several]->CheckSecrets_Diff.context->expect->toBe(3)
  })
  "one less than the lines of the longest value"->test(() => {
    [single, Array.make(~length=12, "a-made-up-line")->Array.join("\n")]
    ->CheckSecrets_Diff.context
    ->expect
    ->toBe(11)
  })
})
