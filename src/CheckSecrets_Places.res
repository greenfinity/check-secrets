// Where a value is: what a "yes" tells below its first line (CheckSecrets_Report).
//
// The answer is given before any of this runs. The search (CheckSecrets_Searcher) says
// which values are there and nothing more, and what it said stands. Only after a "yes"
// the same things are read a second time here, the tracked files, the staged changes or
// the commits, and the places of each value are taken down: a file and a line, never the
// text of the line. A "no" costs nothing of it. What this second look finds or misses
// changes no answer and no status: it can only leave a place unnamed. It throws nothing,
// and what it keeps does not grow with what it reads.
//
// A place is one line of one file, or one of the few other things git writes: the
// message of a commit, its notes, the name of a file. Of each value the first places are
// kept, as many as the report shows, and the others are counted. Whether the name of a
// file may be shown is not decided here, and not read out of what git writes of the
// changes: the report asks git.
//
// The changes are read as git writes them, a diff: `+` before a line the change adds,
// `-` before one it takes out, a space before a line it leaves as it is and shows beside
// the change. The lines are counted from the numbers git gives above each run of them
// (@@ -12,7 +12,8 @@), so that a line of a file is never taken for one of git's own.

// What of a file or of a commit a value is in.
type spot =
  // A line of the file: of the one on disk, or of the version a change makes.
  | Line(int)
  // A line the change leaves as it is, shown beside it: numbered in the version the
  // change makes.
  | Kept(int)
  // A line the change takes out: numbered in the version before it.
  | Removed(int)
  // A line git shows as the heading of a change: one that is not changed, somewhere
  // above this line.
  | Above(int)
  // The name of a file, as git writes it above the changes of the file.
  | Name
  // The message of a commit.
  | Message
  // A note of a commit, which git shows below its message.
  | Notes
  // What git writes above the message: the author, the date.
  | Head
  // Anything else git writes.
  | Other

// What was read.
type from =
  // A tracked file as it is on disk.
  | Disk
  // The staged changes.
  | Staged
  // What git shows of this commit, by the name git writes it under.
  | Commit(string)

// A place: what was read, the file by its path, and what of it. Whether the path may be
// shown is not said here (CheckSecrets_Report asks git).
type place = {from: from, path: option<string>, spot: spot}

// What was found of one value: the first places, how many more there are, and, of a
// range of commits, how many commits have it beside the first.
type found = {places: array<place>, more: int, others: int}

// What is taken down of one group of values. It grows with nothing that is read: the
// places that are kept are few, and the rest are numbers.
type entry = {
  mutable places: array<place>,
  mutable count: int,
  // Of a range of commits: the first commit that has the value, how many commits after
  // it have it, and the last of those that was counted. git writes all it shows of a
  // commit together, so a commit is counted when its name is another than the last.
  mutable first: option<string>,
  mutable others: int,
  mutable last: option<string>,
}

// The places of the values, as they are taken down. The values come in groups: those of
// one group are told as one (CheckSecrets_Report), and have their places together.
type t = {
  // Each value as the bytes it is, with the number of its group.
  needles: array<(NodeJs.Buffer.t, int)>,
  entries: array<entry>,
  // How many places are kept of a group.
  most: int,
  // The second look stopped before its end: what was taken down is not all.
  mutable broken: bool,
}

let make = (groups, ~most) => {
  needles: groups->Array.flatMapWithIndex((values, index) =>
    values->Array.map(value => (value->NodeJs.Buffer.fromString, index))
  ),
  entries: groups->Array.map(_ => {
    places: [],
    count: 0,
    first: None,
    others: 0,
    last: None,
  }),
  most,
  broken: false,
}

// Takes down a place of the group of this number. What reads the places gives each line
// once for a group, and each name of a file once. Of a range of commits the places of
// the first commit that has the value are kept, and the commits after it only counted.
// git shows a merge once for each of its parents (`again`: what is read is a commit that
// was shown before): a place of it that is kept is not kept twice, but past those that
// are kept it can be counted once for each parent.
let add = (places, group, place, ~again=false) =>
  places.entries
  ->Array.get(group)
  ->Option.forEach(entry => {
    let take = () => {
      entry.count = entry.count + 1
      if entry.places->Array.length < places.most {
        entry.places->Array.push(place)
      }
    }
    switch place.from {
    | Commit(commit) =>
      if entry.first == None {
        entry.first = Some(commit)
      }
      if entry.first != Some(commit) {
        if entry.last != Some(commit) {
          entry.last = Some(commit)
          entry.others = entry.others + 1
        }
      } else if !again || place.spot == Name || !(entry.places->Array.some(kept => kept == place)) {
        take()
      }
    | Disk | Staged => take()
    }
  })

// What was found, group by group.
let found = places =>
  places.entries->Array.map(entry => {
    places: entry.places,
    more: entry.count - entry.places->Array.length,
    others: entry.others,
  })

%%private(
  let lineEnd = 10

  // Where the values are in these bytes: the place in them and the group, in the order
  // of the places. A value is taken once in a line: a place is a line.
  let matchesIn = (bytes, needles) => {
    let matches = []
    needles->Array.forEach(((needle, group)) => {
      let rec from = offset =>
        switch bytes->NodeJs.Buffer.indexOfBufferFrom(needle, ~offset) {
        | -1 => ()
        | at =>
          matches->Array.push((at, group))
          switch bytes->NodeJs.Buffer.indexOfIntFrom(lineEnd, ~offset=at) {
          | -1 => ()
          | ended => from(ended + 1)
          }
        }
      from(0)
    })
    matches->Array.toSorted(((one, _), (other, _)) => Int.compare(one, other))
  }
)

// How much of a tracked file is looked through at a time for where the values are.
let span = 1 << 16

// The places of the values in a tracked file as it is on disk: its lines, counted from 1,
// each once for a group of values. A value of several lines is at the line it starts in.
// The file is gone through a stretch at a time, so that what is kept at once does not
// grow with the file: of each value where it comes next, and the places of one stretch.
let inFile = (places, ~path, bytes) => {
  let size = bytes->NodeJs.Buffer.length
  // Where each value comes next, from where the file was gone through to: -1 for one
  // that does not come again.
  let ahead = places.needles->Array.map(((needle, _)) => bytes->NodeJs.Buffer.indexOfBuffer(needle))
  let more = () => ahead->Array.some(at => at >= 0)
  if more() {
    let line = ref(1)
    let position = ref(0)
    // The line each group was taken down at last.
    let taken = Array.make(~length=places.entries->Array.length, 0)
    let rec stretch = start =>
      if start < size && more() {
        // To the end of a line.
        let end_ = switch bytes->NodeJs.Buffer.indexOfIntFrom(
          lineEnd,
          ~offset=Math.Int.min(start + span, size),
        ) {
        | -1 => size
        | at => at + 1
        }
        let matches = []
        places.needles->Array.forEachWithIndex(((needle, group), index) => {
          // A value is taken once in a line: a place is a line.
          let rec from = at =>
            if at >= 0 && at < end_ {
              matches->Array.push((at, group))
              from(
                switch bytes->NodeJs.Buffer.indexOfIntFrom(lineEnd, ~offset=at) {
                | -1 => -1
                | ended => bytes->NodeJs.Buffer.indexOfBufferFrom(needle, ~offset=ended + 1)
                },
              )
            } else {
              ahead->Array.set(index, at)
            }
          from(ahead->Array.get(index)->Option.getOr(-1))
        })
        matches
        ->Array.toSorted(((one, _), (other, _)) => Int.compare(one, other))
        ->Array.forEach(((at, group)) => {
          let rec count = () =>
            switch bytes->NodeJs.Buffer.indexOfIntFrom(lineEnd, ~offset=position.contents) {
            | ended if ended >= 0 && ended < at =>
              line := line.contents + 1
              position := ended + 1
              count()
            | _ => ()
            }
          count()
          if taken->Array.get(group) != Some(line.contents) {
            taken->Array.set(group, line.contents)
            places->add(group, {from: Disk, path: Some(path), spot: Line(line.contents)})
          }
        })
        stretch(end_)
      }
    stretch(0)
  }
}

// The places of the values in every tracked file as it is on disk.
let inTree = (places, root, ~environment) => {
  // git lists a file once for each version it has of it in a merge that is not finished.
  let last = ref(None)
  root->CheckSecrets_Modes.tracked(~environment, (path, bytes) =>
    if last.contents != Some(path) {
      last := Some(path)
      places->inFile(~path, bytes)
    }
  )
}

// Where in what git writes a line is.
type zone =
  // Before anything that is known.
  | Top
  // The lines of a commit above its message.
  | Head
  | Message
  // The notes of a commit, below its message.
  | Notes
  // The changes of a file, outside a run of its lines.
  | File
  // A run of lines of a file, as many as git said above it.
  | Hunk

// What is known of what git wrote so far.
type state = {
  mutable zone: zone,
  mutable commit: option<string>,
  // git shows this commit a second time: a merge, once for each of its parents.
  mutable again: bool,
  mutable path: option<string>,
  // The lines that were read, and the files whose changes were: each has a number. A
  // file whose type changes is shown by git as one that goes and one that comes, under
  // the same first line: that is one file.
  mutable line: int,
  mutable file: int,
  mutable heading: string,
  // The commits that were read, a merge once for each time git shows it.
  mutable commits: int,
  // The numbers of the next line, in the version before the change and in the one it
  // makes, and how many lines of each the run still has.
  mutable old: int,
  mutable new_: int,
  mutable oldLeft: int,
  mutable newLeft: int,
}

%%private(
  let hunk = /^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/

  // The number a pattern caught in its group, counted from 0: `none` when the group is
  // not there.
  let number = (result, group, ~none) =>
    result
    ->RegExp.Result.matches
    ->Array.get(group)
    ->Option.flatMap(text => text)
    ->Option.flatMap(text => text->Int.fromString)
    ->Option.getOr(none)

  // A name git wrote in quotes, from after the first quote: a backslash before a letter
  // or before the three digits of a byte.
  let unquoted = (bytes, ~start, ~end_) => {
    let byte = at => bytes->NodeJs.Buffer.unsafeGet(at)
    let digit = at => at < end_ && byte(at) >= 48 && byte(at) <= 55
    let rec from = (at, read) =>
      if at >= end_ || byte(at) == 34 {
        read
      } else if byte(at) == 92 && digit(at + 1) && digit(at + 2) && digit(at + 3) {
        read->Array.push((byte(at + 1) - 48) * 64 + (byte(at + 2) - 48) * 8 + byte(at + 3) - 48)
        from(at + 4, read)
      } else if byte(at) == 92 && at + 1 < end_ {
        read->Array.push(
          switch byte(at + 1) {
          | 97 => 7
          | 98 => 8
          | 102 => 12
          | 110 => 10
          | 114 => 13
          | 116 => 9
          | 118 => 11
          | other => other
          },
        )
        from(at + 2, read)
      } else {
        read->Array.push(byte(at))
        from(at + 1, read)
      }
    from(start, [])->NodeJs.Buffer.fromArray->NodeJs.Buffer.toString
  }

  // The name of the file of a line of git's that names it (--- a/name, +++ b/name), from
  // after the marks. None where the line names no file (/dev/null: the file is new, or
  // gone) or not in that form.
  let pathOf = (bytes, ~start, ~end_, ~prefix) => {
    let name = if end_ > start && bytes->NodeJs.Buffer.unsafeGet(start) == 34 {
      bytes->unquoted(~start=start + 1, ~end_)
    } else {
      // git writes a tab after a name that has a space in it.
      let end_ = end_ > start && bytes->NodeJs.Buffer.unsafeGet(end_ - 1) == 9 ? end_ - 1 : end_
      bytes->NodeJs.Buffer.subarray(~start, ~end_)->NodeJs.Buffer.toString
    }
    name->String.startsWith(prefix) ? Some(name->String.slice(~start=prefix->String.length)) : None
  }

  // What a line of git's is, from the lines before it. `log`: the lines are those of
  // git log, with commits in them.
  let read = (state, bytes, ~start, ~end_, ~log) => {
    // An empty line in a run is a line that is not changed (diff.suppressBlankEmpty).
    let first = end_ > start ? bytes->NodeJs.Buffer.unsafeGet(start) : 32
    if state.zone == Hunk && (first == 43 || first == 45 || first == 32 || first == 92) {
      let spot = switch first {
      | 43 =>
        let line = state.new_
        state.new_ = line + 1
        state.newLeft = state.newLeft - 1
        Line(line)
      | 45 =>
        let line = state.old
        state.old = line + 1
        state.oldLeft = state.oldLeft - 1
        Removed(line)
      | 32 =>
        let line = state.new_
        state.new_ = line + 1
        state.old = state.old + 1
        state.newLeft = state.newLeft - 1
        state.oldLeft = state.oldLeft - 1
        Kept(line)
      // "\ No newline at end of file": no line of the file.
      | _ => Other
      }
      if state.oldLeft <= 0 && state.newLeft <= 0 {
        state.zone = File
      }
      spot
    } else {
      let text = bytes->NodeJs.Buffer.subarray(~start, ~end_)->NodeJs.Buffer.toString
      if log && text->String.startsWith("commit ") {
        let commit = text->String.split(" ")->Array.get(1)
        state.again = commit == state.commit
        state.commit = commit
        state.commits = state.commits + 1
        state.heading = ""
        state.path = None
        state.zone = Head
        Head
      } else if text->String.startsWith("diff --") {
        state.path = None
        if text != state.heading {
          state.heading = text
          state.file = state.file + 1
        }
        state.zone = File
        Name
      } else {
        switch state.zone {
        | Head =>
          if text == "" {
            state.zone = Message
          }
          Head
        | Message =>
          // git writes the notes below the message, under a line of its own.
          if text == "Notes:" || text->String.startsWith("Notes (") {
            state.zone = Notes
            Notes
          } else {
            Message
          }
        | Notes => Notes
        | Top => Other
        | File | Hunk =>
          state.zone = File
          if text->String.startsWith("--- ") {
            if state.path == None {
              state.path = bytes->pathOf(~start=start + 4, ~end_, ~prefix="a/")
            }
            Name
          } else if text->String.startsWith("+++ ") {
            switch bytes->pathOf(~start=start + 4, ~end_, ~prefix="b/") {
            | Some(path) => state.path = Some(path)
            | None => ()
            }
            Name
          } else {
            switch hunk->RegExp.exec(text) {
            | Some(result) =>
              state.old = result->number(0, ~none=0)
              state.oldLeft = result->number(1, ~none=1)
              state.new_ = result->number(2, ~none=0)
              state.newLeft = result->number(3, ~none=1)
              if state.oldLeft > 0 || state.newLeft > 0 {
                state.zone = Hunk
              }
              Above(state.new_)
            | None => Other
            }
          }
        }
      }
    }
  }
)

// A line of git's that has not ended is kept until it does: one longer than this is not,
// and the second look stops there.
let longest = 1 << 27

// Takes down the places of the values in what git writes of the staged changes, or with
// `log` of the commits of a range. It is fed as the search is, piece by piece
// (CheckSecrets_Git.feed), and is told with `cut` that this was all. It throws nothing:
// what goes wrong while it reads ends the reading, and `broken` says so.
let reader = (places, ~log): CheckSecrets_Searcher.t => {
  let state = {
    zone: Top,
    commit: None,
    again: false,
    path: None,
    line: 0,
    file: 0,
    heading: "",
    commits: 0,
    old: 0,
    new_: 0,
    oldLeft: 0,
    newLeft: 0,
  }
  // Where each group was taken down at last, by the kind of place: a line is one place
  // of a group however many of its values are in it; so is the name of a file, which git
  // writes in more than one line; and so are the message of a commit, its notes and the
  // lines above them, which are more than one line each.
  let last = () => Array.make(~length=places.entries->Array.length, 0)
  let (lines, files, heads, messages, notes, others) = (
    last(),
    last(),
    last(),
    last(),
    last(),
    last(),
  )
  // The pieces of a line that has not ended yet, and how long they are together.
  let pending = ref([])
  let kept = ref(0)
  let readAll = bytes => {
    let matches = bytes->matchesIn(places.needles)
    // The values that start in a line, the first of them at this number among those of
    // the bytes; the number of the first one after the line.
    let rec take = (next, ~spot, ~end_) =>
      switch matches->Array.get(next) {
      | Some((at, group)) if at <= end_ =>
        let (taken, number) = switch spot {
        | Line(_) | Kept(_) | Removed(_) | Above(_) => (lines, state.line)
        | Name => (files, state.file)
        | Head => (heads, state.commits)
        | Message => (messages, state.commits)
        | Notes => (notes, state.commits)
        // What is no line of a file: once for a file, or for a commit.
        | Other => (others, state.file + state.commits + 1)
        }
        if taken->Array.get(group) != Some(number) {
          taken->Array.set(group, number)
          places->add(
            group,
            {
              from: log ? Commit(state.commit->Option.getOr("")) : Staged,
              path: switch spot {
              | Line(_) | Kept(_) | Removed(_) | Above(_) => state.path
              | Name | Message | Notes | Head | Other => None
              },
              spot,
            },
            ~again=state.again,
          )
        }
        take(next + 1, ~spot, ~end_)
      | _ => next
      }
    // Every line is read, with a value in it or not: what a line is depends on the
    // lines before it.
    let rec line = (start, next) =>
      if start < bytes->NodeJs.Buffer.length {
        let end_ = switch bytes->NodeJs.Buffer.indexOfIntFrom(lineEnd, ~offset=start) {
        | -1 => bytes->NodeJs.Buffer.length
        | at => at
        }
        state.line = state.line + 1
        let spot = state->read(bytes, ~start, ~end_, ~log)
        line(end_ + 1, take(next, ~spot, ~end_))
      }
    line(0, 0)
  }
  // Whatever is thrown while a piece is read ends the reading.
  let safely = reading =>
    if !places.broken {
      try reading() catch {
      | _ =>
        places.broken = true
        pending := []
      }
    }
  {
    feed: piece =>
      safely(() =>
        switch piece->NodeJs.Buffer.lastIndexOfInt(lineEnd) {
        | -1 =>
          kept := kept.contents + piece->NodeJs.Buffer.length
          if kept.contents > longest {
            JsError.throwWithMessage("a line is too long to keep")
          }
          pending.contents->Array.push(piece)
        | at =>
          let whole = NodeJs.Buffer.concat(
            pending.contents->Array.concat([piece->NodeJs.Buffer.subarray(~start=0, ~end_=at + 1)]),
          )
          pending := [piece->NodeJs.Buffer.subarrayToEnd(~start=at + 1)]
          kept := piece->NodeJs.Buffer.length - at - 1
          readAll(whole)
        }
      ),
    cut: () =>
      safely(() => {
        let whole = NodeJs.Buffer.concat(pending.contents)
        pending := []
        kept := 0
        readAll(whole)
      }),
    hit: () => false,
    found: () => [],
  }
}

// Looks once more at what the mode names, and takes down the places of the values. An
// Error when it could not look at all of it: the places taken down are then not all.
let look = async (places, mode: CheckSecrets_Arguments.t, ~root, ~environment) => {
  let looked = switch mode {
  | Staged =>
    await CheckSecrets_Modes.stagedOnceMore(root, places->reader(~log=false), ~environment)
  | Tree =>
    switch places->inTree(root, ~environment) {
    | Error(reason) => Error(reason)
    | Ok() =>
      await CheckSecrets_Modes.stagedOnceMore(root, places->reader(~log=false), ~environment)
    }
  | Commits(range) =>
    await CheckSecrets_Modes.commitsOnceMore(root, range, places->reader(~log=true), ~environment)
  }
  places.broken ? Error("the reading stopped before its end") : looked
}
