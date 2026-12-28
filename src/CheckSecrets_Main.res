// The entry point of check-secrets: the command, bin/check-secrets.mjs, runs the compiled
// form of this module in a process of its own, and nothing imports it. All it does is call
// `main` with the process' arguments and working directory, and set the status the process
// ends with.
%%private(let process = NodeJsGaps.Process.process)

process->NodeJsGaps.Process.setExitCode(
  await CheckSecrets.main(
    ~cwd=process->NodeJs.Process.cwd,
    ~arguments=process->NodeJs.Process.argv->Array.slice(~start=2),
  ),
)
