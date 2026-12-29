// Where a value is, taken down for the lines below a "yes": CheckSecrets_Places, called
// without a process, on texts written here in the form git writes its changes in, with
// made-up values. That git writes them so is the matter of CheckSecrets_Report_vitest,
// which runs the command on repositories.
open Vitest
open Expect

let secret = "made-up-secret-0123456789"
let second = "made-up-second-9876543210"

// What is taken down of one value in a text of git's, fed in pieces of this many bytes.
let read = (~log=false, ~pieces=1 << 20, ~most=10, ~values=[[secret]], text) => {
  let places = CheckSecrets_Places.make(values, ~most)
  let reader = places->CheckSecrets_Places.reader(~log)
  let bytes = text->NodeJs.Buffer.fromString
  let rec feed = start =>
    if start < bytes->NodeJs.Buffer.length {
      reader.feed(
        bytes->NodeJs.Buffer.subarray(
          ~start,
          ~end_=Math.Int.min(start + pieces, bytes->NodeJs.Buffer.length),
        ),
      )
      feed(start + pieces)
    }
  feed(0)
  reader.cut()
  places->CheckSecrets_Places.found
}

// The places of the first value.
let placesOf = found =>
  found->Array.get(0)->Option.mapOr([], ({places}: CheckSecrets_Places.found) => places)

// A place in the staged changes. `added`: the changes bring the file in.
let staged = (~added=false, path, spot): CheckSecrets_Places.place => {
  from: Staged,
  path: Some(path),
  added,
  spot,
}

// The changes of one file as git writes them: a line added, one left, one taken out.
let changes = `diff --git a/config.js b/config.js
index 1111111..2222222 100644
--- a/config.js
+++ b/config.js
@@ -3,4 +3,4 @@ function settings() {
   const first = 1;
-  const old = "${secret}";
+  const key = "${secret}";
   const kept = "${secret}";
   return first;
`

"check-secrets, the places of a value in the changes git writes"->describe(() => {
  "a line that is added, by its number in the version the change makes"->test(() => {
    `diff --git a/config.js b/config.js
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/config.js
@@ -0,0 +1,3 @@
+const first = 1;
+const key = "${secret}";
+export {key};
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("config.js", Line(2), ~added=true)])
  })
  "a line taken out by its number before, an added and an unchanged one by theirs after"->test(
    () => {
      changes
      ->read
      ->placesOf
      ->expect
      ->toEqual([
        staged("config.js", Removed(4)),
        staged("config.js", Line(4)),
        staged("config.js", Kept(5)),
      ])
    },
  )
  "the same when git's output arrives in pieces of a few bytes"->test(() => {
    changes->read(~pieces=7)->expect->toEqual(changes->read)
  })
  "a file that is taken out whole, by the name it had"->test(() => {
    `diff --git a/old.js b/old.js
deleted file mode 100644
index 1111111..0000000
--- a/old.js
+++ /dev/null
@@ -1,2 +0,0 @@
-const first = 1;
-const key = "${secret}";
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("old.js", Removed(2))])
  })
  // git counts a run of one line without its length (@@ -1 +1 @@).
  "a run of one line, which git writes without its length"->test(() => {
    `diff --git a/one.txt b/one.txt
index 1111111..2222222 100644
--- a/one.txt
+++ b/one.txt
@@ -1 +1 @@
-nothing
+${secret}
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("one.txt", Line(1))])
  })
  "the line git shows as the heading of a change, as one above the change"->test(() => {
    `diff --git a/settings.sh b/settings.sh
index 1111111..2222222 100644
--- a/settings.sh
+++ b/settings.sh
@@ -7,3 +7,3 @@ key="${secret}"
   line 6
-  line 7
+  line seven
   line 8
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("settings.sh", Above(7))])
  })
  // The lines of a run are counted, so that none of them is taken for a line of git's.
  "lines of a file that look like git's own, as lines of the file"->test(() => {
    `commit 1111111
Author: A Tester <tester-made-up@example.invalid>
Date:   Mon Jan 1 00:00:00 2024 +0000

    notes

diff --git a/notes.txt b/notes.txt
index 1111111..2222222 100644
--- a/notes.txt
+++ b/notes.txt
@@ -1,3 +1,5 @@
--- a/not-a-name.txt
+++ b/not-a-name.txt
+diff --git a/neither b/neither
 commit 1234567
+${secret}
 @@ -1,9 +1,9 @@
`
    ->read(~log=true)
    ->placesOf
    ->expect
    ->toEqual([{from: Commit("1111111"), path: Some("notes.txt"), added: false, spot: Line(4)}])
  })
  "a second run of lines of the same file, counted from its own numbers"->test(() => {
    `diff --git a/long.txt b/long.txt
index 1111111..2222222 100644
--- a/long.txt
+++ b/long.txt
@@ -1,2 +1,3 @@
 one
+two
 three
@@ -40,2 +41,3 @@
 forty
+${secret}
 after
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("long.txt", Line(42))])
  })
  // diff.suppressBlankEmpty: an empty line that is not changed has no space before it.
  "an empty line in a run as a line that is not changed"->test(() => {
    `diff --git a/gaps.txt b/gaps.txt
index 1111111..2222222 100644
--- a/gaps.txt
+++ b/gaps.txt
@@ -1,3 +1,4 @@
 one

+${secret}
 three
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("gaps.txt", Line(3))])
  })
  "the note that a file does not end with a line end as no line of the file"->test(() => {
    `diff --git a/end.txt b/end.txt
index 1111111..2222222 100644
--- a/end.txt
+++ b/end.txt
@@ -1,2 +1,2 @@
 one
-two
\\ No newline at end of file
+${secret}
\\ No newline at end of file
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([staged("end.txt", Line(2))])
  })
  "two values of one line as one place of each"->test(() => {
    `diff --git a/both.txt b/both.txt
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/both.txt
@@ -0,0 +1 @@
+${secret} ${second} ${secret}
`
    ->read(~values=[[secret], [second]])
    ->Array.map(({places}) => places)
    ->expect
    ->toEqual([
      [staged("both.txt", Line(1), ~added=true)],
      [staged("both.txt", Line(1), ~added=true)],
    ])
  })
  "the values of one group together, each place once"->test(() => {
    `diff --git a/both.txt b/both.txt
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/both.txt
@@ -0,0 +1,2 @@
+${secret} ${second}
+${second}
`
    ->read(~values=[[secret, second]])
    ->placesOf
    ->expect
    ->toEqual([staged("both.txt", Line(1), ~added=true), staged("both.txt", Line(2), ~added=true)])
  })
})

"check-secrets, the name of a file as git writes it"->describe(() => {
  // The changes of a new file whose name git writes so, with the value in its one line.
  let named = name =>
    `diff --git ${name} ${name}
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ ${name}
@@ -0,0 +1 @@
+${secret}
`
  let pathOf = text => text->read->placesOf->Array.map(({path}: CheckSecrets_Places.place) => path)
  "with spaces and brackets in it, and the tab git puts after such a name"->test(() => {
    named("b/docs/a folder [x]/notes (1).md\t")
    ->pathOf
    ->expect
    ->toEqual([Some("docs/a folder [x]/notes (1).md")])
  })
  "in quotes, with a quote, a backslash and a tab in it"->test(() => {
    named(`"b/a \\"quoted\\" back\\\\slash\\ttab.txt"`)
    ->pathOf
    ->expect
    ->toEqual([Some(`a "quoted" back\\slash\ttab.txt`)])
  })
  "in quotes, with the bytes of a letter outside ASCII"->test(() => {
    named(`"b/caf\\303\\251.txt"`)->pathOf->expect->toEqual([Some("café.txt")])
  })
  "not at all where git writes it in another form"->test(() => {
    named("w/config.js")->pathOf->expect->toEqual([None])
  })
  "is itself a place, and no file is named for it"->test(() => {
    `diff --git a/${secret}.txt b/${secret}.txt
new file mode 100644
index 0000000..e69de29
`
    ->read
    ->placesOf
    ->expect
    ->toEqual([{from: Staged, path: None, added: false, spot: Name}])
  })
})

// git log, as --format=medium writes a commit.
let log = `commit 1111111
Author: A Tester <tester-made-up@example.invalid>
Date:   Mon Jan 1 00:00:00 2024 +0000

    the first, with ${second} in its message

diff --git a/config.js b/config.js
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/config.js
@@ -0,0 +1,2 @@
+const first = 1;
+const key = "${secret}";

commit 3333333 (from 1111111)
Merge: 1111111 2222222
Author: A Tester <tester-made-up@example.invalid>
Date:   Tue Jan 2 00:00:00 2024 +0000

    a merge

diff --git a/config.js b/config.js
index 2222222..4444444 100644
--- a/config.js
+++ b/config.js
@@ -1,2 +1,3 @@
 const first = 1;
 const key = "${secret}";
+export {key};

commit 3333333 (from 2222222)
Merge: 1111111 2222222
Author: A Tester <tester-made-up@example.invalid>
Date:   Tue Jan 2 00:00:00 2024 +0000

    a merge

diff --git a/config.js b/config.js
index 5555555..4444444 100644
--- a/config.js
+++ b/config.js
@@ -1,2 +1,3 @@
 const first = 1;
 const key = "${secret}";
+export {key};

commit 6666666
Author: A Tester <tester-made-up@example.invalid>
Date:   Wed Jan 3 00:00:00 2024 +0000

    the last

diff --git a/config.js b/config.js
index 4444444..7777777 100644
--- a/config.js
+++ b/config.js
@@ -1,3 +1,2 @@
 const first = 1;
-const key = "${secret}";
 export {key};
`

"check-secrets, the places of a value in the commits git writes"->describe(() => {
  let commit = (~added=false, commit, path, spot): CheckSecrets_Places.place => {
    from: Commit(commit),
    path,
    added,
    spot,
  }
  "the places of the first commit that has it, and the other commits counted"->test(() => {
    log
    ->read(~log=true)
    ->expect
    ->toEqual([
      {
        places: [commit("1111111", Some("config.js"), Line(2), ~added=true)],
        more: 0,
        others: 2,
      },
    ])
  })
  // The commits are read from the oldest on: what one of them brought in is not
  // committed before the range, whichever commit of the range shows it.
  "the name of a file as not committed yet in a commit after the one that brought it in"->test(
    () => {
      log
      ->read(~log=true, ~values=[["export {key};"]])
      ->expect
      ->toEqual([
        {
          places: [commit("3333333", Some("config.js"), Line(3), ~added=true)],
          more: 0,
          others: 1,
        },
      ])
    },
  )
  "the name of a file as committed already where no commit that was read brought it in"->test(
    () => {
      log
      ->String.slice(~start=log->String.indexOf("commit 6666666"))
      ->read(~log=true)
      ->expect
      ->toEqual([{places: [commit("6666666", Some("config.js"), Removed(2))], more: 0, others: 0}])
    },
  )
  "the message of a commit, and the lines above it"->test(() => {
    log
    ->read(~log=true, ~values=[[second], ["tester-made-up@example.invalid"]])
    ->expect
    ->toEqual([
      {places: [commit("1111111", None, Message)], more: 0, others: 0},
      {places: [commit("1111111", None, Head)], more: 0, others: 2},
    ])
  })
  // git shows a merge once for each of its parents: a place of it comes twice.
  "a place of a merge once, though git shows the merge for each of its parents"->test(() => {
    log
    ->String.slice(~start=log->String.indexOf("commit 3333333"))
    ->read(~log=true)
    ->expect
    ->toEqual([{places: [commit("3333333", Some("config.js"), Kept(2))], more: 0, others: 1}])
  })
  "the same when git's output arrives in pieces of a few bytes"->test(() => {
    log->read(~log=true, ~pieces=5)->expect->toEqual(log->read(~log=true))
  })
})

"check-secrets, the places of a value in a tracked file"->describe(() => {
  let inFile = (~most=10, text) => {
    let places = CheckSecrets_Places.make([[secret]], ~most)
    places->CheckSecrets_Places.inFile(
      ~path="notes.txt",
      ~added=false,
      text->NodeJs.Buffer.fromString,
    )
    places->CheckSecrets_Places.found
  }
  let disk = (line): CheckSecrets_Places.place => {
    from: Disk,
    path: Some("notes.txt"),
    added: false,
    spot: Line(line),
  }
  "its lines, counted from 1"->test(() => {
    `${secret}\nnothing\nthe key is ${secret} today\n`
    ->inFile
    ->placesOf
    ->expect
    ->toEqual([disk(1), disk(3)])
  })
  "a line once, however often the value is in it"->test(() => {
    `nothing\n${secret} ${secret} ${secret}\n`->inFile->placesOf->expect->toEqual([disk(2)])
  })
  "a line of a file with CRLF line ends, and the last line without a line end"->test(() => {
    `one\r\ntwo\r\n${secret}`->inFile->placesOf->expect->toEqual([disk(3)])
  })
  "none of a file that has no value"->test(() => {
    "nothing\nof a value\n"->inFile->expect->toEqual([{places: [], more: 0, others: 0}])
  })
  "the first places only, as many as are kept, and the others counted"->test(() => {
    `${secret}\n`
    ->String.repeat(25)
    ->inFile(~most=3)
    ->expect
    ->toEqual([{places: [disk(1), disk(2), disk(3)], more: 22, others: 0}])
  })
})
