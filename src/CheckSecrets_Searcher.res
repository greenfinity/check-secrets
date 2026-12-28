// Looks for the values in what it is fed, piece by piece: a value cut in two by the end of
// a piece is still found, by the tail kept of the piece before.
type t = {
  feed: NodeJs.Buffer.t => unit,
  // Between two things that do not continue each other, two files.
  cut: unit => unit,
  hit: unit => bool,
}

%%private(let nothing = () => NodeJs.Buffer.alloc(0))

let make = values => {
  let needles = values->Array.map(value => value->NodeJs.Buffer.fromString)
  let tail =
    needles->Array.reduce(0, (longest, needle) =>
      Math.Int.max(longest, needle->NodeJs.Buffer.length)
    ) - 1
  let kept = ref(nothing())
  let hit = ref(false)
  {
    feed: piece => {
      let text = NodeJs.Buffer.concat([kept.contents, piece])
      if needles->Array.some(needle => text->NodeJs.Buffer.includesBuffer(needle)) {
        hit := true
      }
      kept :=
        text->NodeJs.Buffer.subarrayToEnd(~start=Math.Int.max(0, text->NodeJs.Buffer.length - tail))
    },
    cut: () => kept := nothing(),
    hit: () => hit.contents,
  }
}
