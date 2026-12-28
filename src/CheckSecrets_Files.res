// Which files hold the secrets check-secrets looks for. The rule is in this module and
// nowhere else in the check: the test of a file's name, and the words an answer names the
// rule with. Its cases are in CheckSecrets_Files_vitest.res.
//
// The rule: the env files of the repository root, .env and every .env.* (.env.local,
// .env.development, .env.test.local, …), which a repository keeps out of git. The one env
// file that is committed, .env.example, holds no secret and is not read.
let isSecretsFile = name =>
  name == ".env" || (name->String.startsWith(".env.") && name != ".env.example")

// Why nothing was looked for in a root that has no such file.
let noneIn = root => `there is no .env or .env.* in ${root} (.env.example is not read)`

// The secrets files among the names of a folder, in the order they are read and named.
let among = names => names->Array.filter(isSecretsFile)->Array.toSorted(String.compare)
