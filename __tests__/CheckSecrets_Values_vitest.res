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
