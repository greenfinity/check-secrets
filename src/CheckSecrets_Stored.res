// The commits of a range as git has stored them, read out of what `git cat-file --batch`
// writes: for each commit a line that names it and its size, the commit, and a line end.
//
// What is searched of a stored commit is what `git log` shows of it and the check looks
// at there: who made it (the name and the address of the author and of the committer)
// and its message, here byte for byte as the commit holds them. The rest of a commit is
// not searched: the ids of its tree and of its parents and the times it was made at,
// which are no text that a person wrote (an env file that holds the id or the time of a
// deployed commit would stop the push of that commit, or of every commit made on top of
// it), and with them the encoding it names, a signature and the tag of a merged tag,
// which `git log` does not show either.
type t = {
  // Fed with the output of the command.
  reader: CheckSecrets_Searcher.t,
  // Whether the output was a row of whole commits, to its end: when it was not, what was
  // searched is not all there was.
  whole: unit => bool,
}

// What the next byte belongs to.
type place =
  // The line that names a commit and its size.
  | Name
  // The lines of the commit before its message, the empty line included.
  | Head
  | Message
  // The line end after a commit.
  | End
  // Something else than a commit was written: nothing more is read.
  | Broken

%%private(
  let lineEnd = 10

  let searched = line => line->String.startsWith("author ") || line->String.startsWith("committer ")
)

let make = (search: CheckSecrets_Searcher.t) => {
  let place = ref(Name)
  // The bytes of the commit that are still to come.
  let left = ref(0)
  // The parts of the line being read, of a name or of a head.
  let line = ref([])
  let started = () => {
    line := []
    place := (left.contents == 0 ? End : Head)
  }
  // A line of the name or of the head is whole.
  let ended = () => {
    let bytes = line.contents->NodeJs.Buffer.concat
    let text = bytes->NodeJs.Buffer.toString
    line := []
    switch place.contents {
    | Name =>
      switch text->String.trim->String.split(" ") {
      | [_, "commit", size] =>
        switch size->Int.fromString {
        | Some(size) =>
          left := size
          started()
        | None => place := Broken
        }
      | _ => place := Broken
      }
    | _ =>
      if text->searched {
        // The name and the address: up to the `>` that ends the address. After it the
        // line has the time, as a number.
        search.feed(
          switch bytes->NodeJs.Buffer.lastIndexOfString(">") {
          | -1 => bytes
          | last =>
            NodeJs.Buffer.concat([
              bytes->NodeJs.Buffer.subarray(~start=0, ~end_=last + 1),
              "\n"->NodeJs.Buffer.fromString,
            ])
          },
        )
      }
      place := (left.contents == 0 ? End : text == "\n" ? Message : Head)
    }
  }
  {
    reader: {
      feed: piece => {
        let length = piece->NodeJs.Buffer.length
        let position = ref(0)
        while position.contents < length && place.contents != Broken {
          let index = position.contents
          switch place.contents {
          | Name | Head =>
            // Up to the end of the line, of the commit or of the piece.
            let limit =
              place.contents == Head ? Math.Int.min(length, index + left.contents) : length
            let stop = switch piece->NodeJs.Buffer.indexOfIntFrom(lineEnd, ~offset=index) {
            | -1 => limit
            | found => Math.Int.min(found + 1, limit)
            }
            line.contents->Array.push(piece->NodeJs.Buffer.subarray(~start=index, ~end_=stop))
            if place.contents == Head {
              left := left.contents - (stop - index)
            }
            position := stop
            if piece->NodeJs.Buffer.unsafeGet(stop - 1) == lineEnd {
              ended()
            } else if place.contents == Head && left.contents == 0 {
              // A commit that ends inside its head, without a line end.
              ended()
            }
          | Message =>
            let stop = Math.Int.min(length, index + left.contents)
            search.feed(piece->NodeJs.Buffer.subarray(~start=index, ~end_=stop))
            left := left.contents - (stop - index)
            position := stop
            if left.contents == 0 {
              place := End
            }
          | End =>
            if piece->NodeJs.Buffer.unsafeGet(index) == lineEnd {
              search.cut()
              place := Name
              position := index + 1
            } else {
              place := Broken
            }
          | Broken => ()
          }
        }
      },
      cut: () => search.cut(),
      hit: () => search.hit(),
      found: () => search.found(),
    },
    whole: () => place.contents == Name && line.contents->Array.length == 0,
  }
}
