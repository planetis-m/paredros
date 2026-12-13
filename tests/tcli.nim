## The command line: the CLI passes its config on, run with the fake
## `claude`; an error result ends paredros with its message and exit status
## 1; no command prints the help.

import std/[syncio, strutils, os, paths, envvars, assertions, opt, result]
import fixtures
import ../paredros/session

setUp()

proc paredros(args: openArray[string]): Completed =
  ## bin/paredros run with args, as a user runs it.
  var argv = @[(try: $paths.getCurrentDir() except: ".") & "/bin/paredros"]
  for a in args: argv.add a
  let ran = run(argv, 120)
  if ran.isErr: quit ran.error("")
  result = ran.get(Completed())

block the_script_passes_its_config_on:
  # run as a program, paredros must hand --config to the modules that use it
  try: putEnv("XDG_DATA_HOME", tmp() & "/script-state") except: quit "cannot set the environment"
  let log = fake([("T", @["C1", "C2", "T1", "T2"])])
  let r = paredros(["--session=" & Solo.substr(0, 7), "--config=" & example(), "brief"])
  assert r.code == 0, r.output & r.errors
  var told = false
  for p in prompts(log):
    if "people writing Nimony code" in p: told = true
  assert told, "the config's users in the prompt"
  assert r.output == "#1: new item: T\n#1: written\n", "what it did: " & r.output
  assert dirExists(&(tmp(), "/script-state/paredros/briefs/", Solo.substr(0, 7))),
    "the state it was given"
  try: putEnv("XDG_DATA_HOME", tmp() & "/state") except: quit "cannot set the environment"

block parallel_briefs_run_across_jobs:
  # bin/paredros inherits the test environment in its startup envp, so parfor
  # worker threads run fakeclaude in parallel without touching real state.
  try: putEnv("XDG_DATA_HOME", tmp() & "/par-state") except: quit "cannot set the environment"
  let log = fake([("Parser accepts empty input", @["C1", "T1"]),
                  ("Quotes are escaped", @["C2", "T1", "T2"])])
  let r = paredros(["--session=" & Solo.substr(0, 7), "--jobs=2", "brief"])
  assert r.code == 0, r.output & r.errors
  assert r.output == "#1: new item: Parser accepts empty input\n" &
                     "#2: new item: Quotes are escaped\n#1: written\n#2: written\n", r.output
  assert prompts(log).len == 3, "the split and both briefs"
  try: putEnv("XDG_DATA_HOME", tmp() & "/state") except: quit "cannot set the environment"

block errors_end_paredros_with_their_message:
  var r = paredros(["--session=nomatch", "brief"])
  assert r.code == 1 and r.errors == "paredros: no session matches 'nomatch'\n", r.errors
  r = paredros(["--session=" & Sid.substr(0, 7), &("--config=", tmp(), "/missing.json"), "serve"])
  assert r.code == 1 and r.errors == &("paredros: no config file ", tmp(), "/missing.json\n"),
    r.errors
  writeText(tmp() & "/bad.json", "{\"spek\": \"x\"}")
  r = paredros(["--session=" & Sid.substr(0, 7), &("--config=", tmp(), "/bad.json"), "brief"])
  assert r.code == 1 and r.errors.startsWith("paredros: unknown key 'spek'"), r.errors
  r = paredros(["--session=" & Sid.substr(0, 7), "brief", "x"])
  assert r.code == 1 and r.errors == "paredros: invalid value for N: x\n", r.errors
  # the companion is set up when the server starts: a session without a
  # working directory stops it there
  writeJsonl(tmp() & "/claude/projects/-nowhere/88888888-0000-0000-0000-000000000000.jsonl",
             [user("hello", "2026-11-09T08:00:00Z")])
  r = paredros(["--session=88888888", "serve", "--port=0"])
  assert r.code == 1 and r.errors == "paredros: cannot find the session's working directory\n",
    r.errors

block no_command_prints_the_help:
  let r = paredros(["--session=" & Sid.substr(0, 7)])
  assert "Usage: paredros [options] brief [N...] | serve" in r.output, r.output
  assert "--port=PORT" in r.output and "--jobs=JOBS" in r.output, "every option"
  # exit status 1 after "[Error] missing arguments" (the GAP in paredros.nim)
  assert r.code == 1

tearDown()
