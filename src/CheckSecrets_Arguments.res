// The arguments of check-secrets: what it is asked to look at.
//
//   (none)              the staged changes
//   --tree              every tracked file as it is on disk, and the staged changes
//   --commits <range>   the changes and messages of these commits, e.g. main..HEAD
//
// `install-hooks` as the first argument is another command, with arguments of its own
// (CheckSecrets_InstallHooks), and is none of these.
type t =
  | Staged
  | Tree
  | Commits(string)

let usage = `usage: check-secrets [--tree | --commits <range>]\n${CheckSecrets_InstallHooks.usage}`

// None for anything else: an option it does not know, a range that is missing or empty,
// an argument too many.
let parse = arguments =>
  switch arguments {
  | [] => Some(Staged)
  | ["--tree"] => Some(Tree)
  | ["--commits", range] if range != "" => Some(Commits(range))
  | _ => None
  }
