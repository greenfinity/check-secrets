// Looks for the values in what it is fed, piece by piece: a value cut in two by the end of
// a piece is still found, by the tail kept of the piece before.
type t = {
  feed: NodeJs.Buffer.t => unit,
  // Between two things that do not continue each other, two files.
  cut: unit => unit,
  hit: unit => bool,
  // The values that were found so far.
  found: unit => array<string>,
}

%%private(let nothing = () => NodeJs.Buffer.alloc(0))

let make = values => {
  let needles = values->Array.map(value => (value, value->NodeJs.Buffer.fromString))
  let tail =
    needles->Array.reduce(0, (longest, (_, needle)) =>
      Math.Int.max(longest, needle->NodeJs.Buffer.length)
    ) - 1
  let kept = ref(nothing())
  // Which values were found: a "yes" has to tell each of them.
  let found = Set.make()
  {
    feed: piece => {
      let text = NodeJs.Buffer.concat([kept.contents, piece])
      needles->Array.forEach(((value, needle)) =>
        if !(found->Set.has(value)) && text->NodeJs.Buffer.includesBuffer(needle) {
          found->Set.add(value)
        }
      )
      kept :=
        text->NodeJs.Buffer.subarrayToEnd(~start=Math.Int.max(0, text->NodeJs.Buffer.length - tail))
    },
    cut: () => kept := nothing(),
    hit: () => found->Set.size > 0,
    found: () => found->Set.toArray,
  }
}
