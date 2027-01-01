# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.

## Ordered clean-room README quick-start scenario: runs the exact commands
## documented in README.md's Quick start section, in order, from a fresh
## temporary directory outside the checkout using this checkout's compiled
## `isonim-blog` binary, real loopback HTTP `serve`, real `check` and `build`,
## real `git`, real `just`, and a real sandboxed `nix build` of the generated
## site flake.
##
## Test double, and why: `wrangler` is a stub executable placed first on PATH
## that records its exact argv, stdin, and the built `public/` directory state
## without touching Cloudflare or the network (live `wrangler login`, project
## creation and production deploy are external human steps requiring live
## Cloudflare credentials). A local bare git repository stands in for `origin`
## so `just publish` pushes its real annotated `published/*` tag without
## leaving the machine.
##
## Like `test_cli_scaffold` and `test_deploy_recipe`, this suite builds the
## generated site flake with `nix build` (needing the Nix daemon) and binds a
## loopback port for `serve`, so it runs under `nix develop` rather than the
## package's sandboxed checkPhase.
import std/[unittest, net, httpclient, monotimes, times, sequtils]
import ./site_helpers

proc freePort(): int =
  let socket = newSocket()
  socket.bindAddr(Port(0), "127.0.0.1")
  result = socket.getLocalAddr()[1].int
  socket.close()

proc httpGet(port: int; path: string): tuple[status: int, body: string] =
  let client = newHttpClient(timeout = 10_000)
  defer: client.close()
  let response = client.request("http://127.0.0.1:" & $port & path)
  (response.code.int, response.body)

proc waitFor(condition: proc(): bool; seconds: int): bool =
  let deadline = getMonoTime() + initDuration(seconds = seconds)
  while getMonoTime() < deadline:
    if condition(): return true
    sleep(200)
  false

proc stubWrangler(directory: string): tuple[bin, log, input, publicCheck: string] =
  result.bin = directory / "stub-bin"
  result.log = directory / "wrangler-calls.log"
  result.input = directory / "wrangler-stdin.log"
  result.publicCheck = directory / "wrangler-public.log"
  createDir(result.bin)
  writeFile(result.bin / "wrangler", "#!" & tool("bash") & "\n" &
    "IFS=$'\\t'; printf '%s\\n' \"$*\" >> " & quoteShell(result.log) & "\n" &
    "if [ -s public/index.html ] && [ -s public/posts/first-notes/index.html ]; then " &
      "echo 'public-ok' >> " & quoteShell(result.publicCheck) & "; fi\n" &
    "cat >> " & quoteShell(result.input) & "\n")
  setFilePermissions(result.bin / "wrangler", {fpUserRead, fpUserWrite, fpUserExec})

proc wranglerCalls(log: string): seq[seq[string]] =
  if not fileExists(log): return
  for line in readFile(log).splitLines():
    if line.len > 0: result.add line.split('\t')

proc publishedTags(site: string): seq[string] =
  for line in runProcess(tool("git"), ["-C", site, "tag", "--list", "published/*"]).output.splitLines():
    if line.len > 0: result.add line

suite "README quick-start scenario":
  test "README.md documents the exact ordered quick-start commands and compiled --help matches llms-full.txt":
    let readme = readFile(repoRoot / "README.md")
    let quickStartAt = readme.find("## Quick start")
    check quickStartAt >= 0
    let docsAt = readme.find("## Documentation", max(quickStartAt, 0))
    check docsAt > quickStartAt
    let section = readme[quickStartAt ..< docsAt]
    # Assert every quick-start command appears in exact documented order.
    let expectedOrder = [
      "isonim-blog new site ~/my-blog --deploy cloudflare-pages",
      "isonim-blog new post \"First notes\"",
      "isonim-blog serve --drafts",
      "isonim-blog check",
      "isonim-blog build",
      "git init -b main && git add -A && git commit -m \"First version\"",
      "git remote add origin <your repository>",
      "wrangler login",
      "just publish",
      "just deploy-preview",
    ]
    var cursor = 0
    for snippet in expectedOrder:
      let found = section.find(snippet, cursor)
      checkpoint "Looking for in order: " & snippet
      check found >= cursor
      cursor = found + snippet.len

    # Verify the compiled CLI binary's --help output matches llms-full.txt.
    let work = createTempDir("isonim-blog-help-sync-", "")
    defer: removeDir(work)
    let cli = compileCli(work)
    let help = runProcess(cli, ["--help"])
    check help.code == 0
    let llmsFull = readFile(repoRoot / "llms-full.txt")
    for line in help.output.splitLines():
      if line.startsWith("Usage:") or line.strip().startsWith("or:"):
        checkpoint "Usage line: " & line
        check line in llmsFull

  test "clean-room quick start: new site -> new post -> serve -> check -> build -> deploy-preview -> publish":
    let work = createTempDir("isonim-blog-quickstart-", "")
    defer: removeDir(work)
    let cli = compileCli(work)
    let site = work / "my-blog"
    let stub = stubWrangler(work)
    let cliEnv = @[
      ("ISONIM_BLOG_REVISION", "0123456789abcdef0123456789abcdef01234567"),
      ("PATH", stub.bin & PathSep & getEnv("PATH")),
    ] & @gitIdentity

    # Step 1 (README step 2): new site --deploy cloudflare-pages, update url, new post.
    let created = runProcess(cli, ["new", "site", site, "--deploy", "cloudflare-pages"],
      cwd = work, extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint created.output
    check created.code == 0
    check fileExists(site / "site.toml")
    check fileExists(site / "Justfile")
    check fileExists(site / "static/_headers")

    let oldToml = readFile(site / "site.toml")
    check "https://example.org" in oldToml
    writeFile(site / "site.toml", oldToml.replace("https://example.org", "https://my-blog.pages.dev"))

    let posted = runProcess(cli, ["new", "post", "First notes"],
      cwd = site, extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint posted.output
    check posted.code == 0
    var createdPost = ""
    for file in walkDirRec(site / "posts", relative = true):
      if file.endsWith("-first-notes.md"): createdPost = file
    check createdPost.len > 0

    # Step 2 (README step 3): serve --drafts on loopback, verify HTTP 200 on home & new post, stop by handle.
    let port = freePort()
    let serveEnv = newStringTable(modeCaseSensitive)
    for key, value in envPairs(): serveEnv[key] = value
    if serveEnv.hasKey("SOURCE_DATE_EPOCH"): serveEnv.del("SOURCE_DATE_EPOCH")
    let server = startProcess(cli, workingDir = site,
      args = ["serve", "--drafts", "--port", $port], env = serveEnv,
      options = {poStdErrToStdOut})
    var serverStopped = false
    proc stopServer() =
      if not serverStopped:
        serverStopped = true
        server.terminate()
        discard server.waitForExit()
        server.close()
    defer: stopServer()

    check waitFor(proc(): bool =
      try: httpGet(port, "/").status == 200 except CatchableError: false, 300)
    let homeResp = httpGet(port, "/")
    check homeResp.status == 200
    check "First notes" in homeResp.body
    check "Hello, world" in homeResp.body
    let postResp = httpGet(port, "/posts/first-notes/")
    check postResp.status == 200
    check "First notes" in postResp.body
    stopServer()

    # Step 3 (README step 4): check and build into public/.
    let checked = runProcess(cli, ["check"], cwd = site, extraEnv = cliEnv,
      removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint checked.output
    check checked.code == 0
    check " 0 errors" in checked.output

    let built = runProcess(cli, ["build"], cwd = site, extraEnv = cliEnv,
      removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint built.output
    check built.code == 0
    for rel in ["index.html", "posts/first-notes/index.html", "feed.xml",
        "atom.xml", "sitemap.xml", "_headers", "build.json"]:
      checkpoint rel
      check fileExists(site / "public" / rel)
    check "https://my-blog.pages.dev/posts/first-notes/" in readFile(site / "public/sitemap.xml")

    # Step 4 (README step 5): git init, lock flake against checkout, commit, add origin,
    # run deploy-preview and publish against stub wrangler (zero network calls).
    let framework = frameworkCopy(work)
    let locked = runProcess(tool("nix"), ["flake", "lock", "--override-input",
      "isonim-blog", "path:" & framework], cwd = site, extraEnv = cliEnv)
    checkpoint locked.output
    check locked.code == 0

    gitCommitAll(site, "First version")
    let remote = work / "origin.git"
    check runProcess(tool("git"), ["init", "--quiet", "--bare", remote], extraEnv = cliEnv).code == 0
    check runProcess(tool("git"), ["-C", site, "remote", "add", "origin", remote], extraEnv = cliEnv).code == 0
    let head = runProcess(tool("git"), ["-C", site, "rev-parse", "HEAD"], extraEnv = cliEnv).output.strip()

    # Preview deploy from a non-production branch.
    check runProcess(tool("git"), ["-C", site, "checkout", "-q", "-b", "preview-check"],
      extraEnv = cliEnv).code == 0
    let preview = runProcess(tool("just"), ["deploy-preview"], cwd = site,
      extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint preview.output
    check preview.code == 0

    # Production publish from main with typed confirmation.
    check runProcess(tool("git"), ["-C", site, "checkout", "-q", "main"],
      extraEnv = cliEnv).code == 0
    let published = runProcess(tool("just"), ["publish"], cwd = site,
      input = "publish my-blog\n", extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
    checkpoint published.output
    check published.code == 0

    check wranglerCalls(stub.log) == @[
      @["pages", "deploy", "public", "--project-name=my-blog",
        "--branch=preview-check", "--commit-hash=" & head],
      @["pages", "deploy", "public", "--project-name=my-blog",
        "--branch=main", "--commit-hash=" & head],
    ]
    check readFile(stub.publicCheck).splitLines().filterIt(it == "public-ok").len == 2
    check readFile(stub.input) == ""
    let tags = publishedTags(site)
    check tags.len == 1
    check publishedTags(remote) == tags
