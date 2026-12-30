// The search in what git shows of changes: the output of `git diff` and of `git log -p`.
//
// A diff puts a mark before every line of a file: `+` before an added line, `-` before a
// removed one, a space before an unchanged one. A value of one line is in such a line as
// it stands, and the plain search of the output as it is finds it (`whole`). A value of
// several lines is not: between two of its lines the output has a mark that the value has
// not. So for those values git is asked a second time, for a diff with more unchanged
// lines around a change, and that output is read as the two files it is a diff of, the
// marks taken off (`make`):
//   - the new side: the added and the unchanged lines, in their order;
//   - the old side: the removed and the unchanged lines.
// A value that a change put into a file whole, or took out of it, or put together by
// changing one of its lines, is on one of the two sides as it stands in the file. The
// lines of the two sides are not mixed, so that a removed line and an added one do not
// make up a value together that is in neither file.
//
// What is a line of a file and what is not is told by the first character of a line of
// the output, and nothing else is parsed. Every other line (the header of a file or of a
// hunk, and an empty line, which no file's line is, since each has its mark) ends what
// the sides hold: a value is not put together across two hunks, two files or two commits.
// The one exception is the line git writes after the last line of a file that does not
// end with a line end (`\ No newline at end of file`): it belongs to one side, and the
// other goes on after it.
//
// The two outputs are kept apart on purpose. The wider one shows unchanged lines far from
// a change, and a value of one line that stands there is in the file already, and no part
// of the change: it is looked for only in the output with git's own three lines, and
// only a value of several lines in the wider one.

// The unchanged lines around a change in the output that is searched as it is: git's
// own three. Set by an option, they are not the configuration's to choose (diff.context).
let narrow = 3

// The unchanged lines in the output that is read for values of several lines: as many
// as put a value whole on a side when a change touches any line of it.
let context = values => Math.Int.max(narrow, values->CheckSecrets_Values.mostLines - 1)

// The lines of the output, by their first character.
type line =
  // A line of the new file only, of the old file only, of both.
  | Added
  | Removed
  | Unchanged
  // "\ No newline at end of file".
  | NoLineEnd
  // Any other: no line of a file.
  | Other

%%private(
  let lineEnd = 10

  let kindOf = mark =>
    switch mark {
    | 43 => Added
    | 45 => Removed
    | 32 => Unchanged
    | 92 => NoLineEnd
    | _ => Other
    }
)

// A search of the wider output for those of these values that have several lines, in its
// two sides. It is fed as git writes, in pieces cut anywhere. A value of one line is not
// looked for here.
let make = (values): CheckSecrets_Searcher.t => {
  switch values->CheckSecrets_Values.ofSeveralLines {
  | [] => {feed: _ => (), cut: () => (), hit: () => false, found: () => []}
  | several =>
    let added = CheckSecrets_Searcher.make(several)
    let removed = CheckSecrets_Searcher.make(several)
    // The line the next byte belongs to; None when it is the first byte of a line.
    let line = ref(None)
    {
      feed: piece => {
        let length = piece->NodeJs.Buffer.length
        // The parts of this piece for each side, since its start or the last cut.
        let newSide = ref([])
        let oldSide = ref([])
        let hand = () => {
          if newSide.contents->Array.length > 0 {
            added.feed(newSide.contents->NodeJs.Buffer.concat)
            newSide := []
          }
          if oldSide.contents->Array.length > 0 {
            removed.feed(oldSide.contents->NodeJs.Buffer.concat)
            oldSide := []
          }
        }
        let position = ref(0)
        while position.contents < length {
          let kind = switch line.contents {
          | Some(kind) => kind
          | None =>
            // The first byte of a line: its mark, which is on neither side.
            let mark = piece->NodeJs.Buffer.unsafeGet(position.contents)
            let kind = mark->kindOf
            if kind == Other {
              hand()
              added.cut()
              removed.cut()
            }

            // An empty line has no mark: its first byte is its line end.
            if mark != lineEnd {
              position := position.contents + 1
            }
            kind
          }
          // The rest of the line that is in this piece, with its line end.
          let stop = switch piece->NodeJs.Buffer.indexOfIntFrom(
            lineEnd,
            ~offset=position.contents,
          ) {
          | -1 => length
          | found => found + 1
          }
          let ended =
            stop > position.contents && piece->NodeJs.Buffer.unsafeGet(stop - 1) == lineEnd
          let part = piece->NodeJs.Buffer.subarray(~start=position.contents, ~end_=stop)
          switch kind {
          | Added => newSide.contents->Array.push(part)
          | Removed => oldSide.contents->Array.push(part)
          | Unchanged =>
            newSide.contents->Array.push(part)
            oldSide.contents->Array.push(part)
          | NoLineEnd | Other => ()
          }
          line := (ended ? None : Some(kind))
          position := stop
        }
        hand()
      },
      cut: () => {
        added.cut()
        removed.cut()
        line := None
      },
      hit: () => added.hit() || removed.hit(),
      found: () => added.found()->Array.concat(removed.found()),
    }
  }
}

// The searches of what a mode looks at, for these values.
type t = {
  // Of a file, and of git's output as it is: every value.
  whole: CheckSecrets_Searcher.t,
  // Of the two sides of the wider output: the values of several lines.
  sides: CheckSecrets_Searcher.t,
  // The unchanged lines of the wider output; None when no value has several lines, and
  // git is not asked for it.
  wide: option<int>,
}

let searches = values => {
  whole: CheckSecrets_Searcher.make(values),
  sides: make(values),
  wide: values->CheckSecrets_Values.ofSeveralLines == [] ? None : Some(context(values)),
}

// Whether any of them found a value.
let hit = searches => searches.whole.hit() || searches.sides.hit()

// The values they found, each once: a "yes" has to tell each of them.
let found = searches =>
  searches.whole.found()->Array.concat(searches.sides.found())->Set.fromArray->Set.toArray
