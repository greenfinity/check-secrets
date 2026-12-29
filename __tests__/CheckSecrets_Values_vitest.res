// The values check-secrets looks for of an env file's text, with made-up values: as
// Node's parser reads them, and as a shell that sources the file cuts them out of a line.
open Vitest
open Expect

let secret = "made-up-secret-0123456789"

// The part before the `#` has fewer than 8 characters.
let hashed = "abcd#made-up-0123456789"

"check-secrets, the value of a line as the shell cuts it"->describe(() => {
  let raw = CheckSecrets_Values.rawValues
  "a plain line"->test(() => {
    `KEY=${secret}\n`->raw->expect->toEqual([secret])
  })
  "a # inside the value stays"->test(() => {
    `KEY=${hashed}\n`->raw->expect->toEqual([hashed])
  })
  "a comment after the value goes"->test(() => {
    `KEY=${hashed} # a made-up account\n`->raw->expect->toEqual([hashed])
  })
  "a value in single quotes is what is between them"->test(() => {
    `KEY='${hashed}' # a comment\n`->raw->expect->toEqual([hashed])
  })
  "a value in double quotes is what is between them"->test(() => {
    `KEY="${secret} and more"\n`->raw->expect->toEqual([`${secret} and more`])
  })
  "export, an indent and spaces around the equals sign are read through"->test(() => {
    `  export KEY = ${secret}  \n`->raw->expect->toEqual([secret])
  })
  "a line that sets nothing but has a comment gives an empty value"->test(() => {
    `KEY= # the key of a made-up account\n`->raw->expect->toEqual([""])
  })
  "a comment line sets nothing"->test(() => {
    `# KEY=${secret}\n`->raw->expect->toEqual([])
  })
  "every line of a text with CRLF line ends"->test(() => {
    `OTHER=1\r\nKEY=${secret}\r\n`->raw->expect->toEqual(["1", secret])
  })
  // The shell ends the assignment at an unquoted `;`, and this does not: of such a line
  // the shell's value is not looked for.
  "an unquoted value is taken up to the end of its line, a ; and what follows included"->test(
    () => {
      `KEY=${secret}; OTHER=1\n`->raw->expect->toEqual([`${secret}; OTHER=1`])
    },
  )
})

"check-secrets, the values of an env file's text"->describe(() => {
  let values = CheckSecrets_Values.valuesOf
  "the parser's value and the shell's, which are the same for a plain line"->test(() => {
    `KEY=${secret}\n`->values->expect->toEqual([secret, secret])
  })
  "the two differ for a # inside a value: the parser stops at it"->test(() => {
    `KEY=${hashed}\n`->values->expect->toEqual(["abcd", hashed])
  })
  "every variable of the text, whatever its name"->test(() => {
    `A=first-made-up\nB='second-made-up'\n`
    ->values
    ->expect
    ->toEqual(["first-made-up", "second-made-up", "first-made-up", "second-made-up"])
  })
  "nothing of an empty text"->test(() => {
    ""->values->expect->toEqual([])
  })
})

"check-secrets, the values worth looking for"->describe(() => {
  let lookedFor = CheckSecrets_Values.lookedFor
  "each value once"->test(() => {
    [secret, secret, hashed]->lookedFor->expect->toEqual([secret, hashed])
  })
  "none shorter than 8 characters"->test(() => {
    ["8080", "abcd", "1234567", "12345678"]->lookedFor->expect->toEqual(["12345678"])
  })
  "trimmed, and measured after that"->test(() => {
    ["  1234567  ", ` ${secret} `]->lookedFor->expect->toEqual([secret])
  })
  "nothing of a file that has only short values"->test(() => {
    ["1", "8080", ""]->lookedFor->expect->toEqual([])
  })
})

// What a "yes" tells a value by: the name of its variable, or the number of its line.
"check-secrets, what tells a value of an env file"->describe(() => {
  let named = CheckSecrets_Values.namedOf
  let variable = (name, value): CheckSecrets_Values.named => {name: Variable(name), value}
  let line = (line, value): CheckSecrets_Values.named => {name: Line(line), value}
  "the name of its variable, for the parser's value and for the shell's"->test(() => {
    `KEY=${secret}\n`->named->expect->toEqual([variable("KEY", secret), variable("KEY", secret)])
  })
  "the name without export, quotes and the spaces around the equals sign"->test(() => {
    `  export KEY = "${secret}"  # a made-up account\n`
    ->named
    ->expect
    ->toEqual([variable("KEY", secret), variable("KEY", secret)])
  })
  "the name of each of two variables that have one value"->test(() => {
    `KEY=${secret}\nCOPY='${secret}'\n`
    ->named
    ->Array.filterMap(
      ({name, value}) =>
        switch name {
        | Variable(name) if value == secret => Some(name)
        | _ => None
        },
    )
    ->Set.fromArray
    ->Set.toArray
    ->Array.toSorted(String.compare)
    ->expect
    ->toEqual(["COPY", "KEY"])
  })
  "a name with a dot or a dash in it, which the parser takes and the shell does not"->test(() => {
    `my.key-1=${secret}\n`->named->expect->toEqual([variable("my.key-1", secret)])
  })
  // What the parser takes for a name there is any text before the `=`: it is not shown.
  "the number of the line, where what stands before the equals sign is no plain name"->test(() => {
    `PORT=8080\nsome words here=${secret}\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([line(2, secret)])
  })
  "the number of the last line that sets such a name, as the parser takes the last"->test(() => {
    `a b=first-made-up\nPORT=8080\na b=${secret}\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([line(3, secret)])
  })
  // A line of a value of several lines that looks like one that sets a variable: what
  // stands before its `=` is a piece of the value, and is never shown as a name.
  "the number of the line, for a line inside a value of several lines"->test(() => {
    `KEY="first line\nINNER=${secret}\nlast line"\n`
    ->named
    ->Array.filter(({value}) => value == secret)
    ->expect
    ->toEqual([line(2, secret)])
  })
  "the name of the variable, for the whole of a value of several lines"->test(() => {
    `KEY="first line\nINNER=${secret}\nlast line"\n`
    ->named
    ->Array.filter(({name}) => name == Variable("KEY"))
    ->Array.length
    ->expect
    ->toBe(2)
  })
  "the values in the order of what is looked for, with nothing added or left out"->test(() => {
    let text = `A=first-made-up\nB='second-made-up'\nKEY=${hashed} # a comment\n`
    text->named->Array.map(({value}) => value)->expect->toEqual(text->CheckSecrets_Values.valuesOf)
  })
})
