# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.

## End-to-end macOS smoke test (`just test-macos-smoke`): compiles this
## checkout's real `isonim-blog` CLI binary and exercises `new site`, `build`,
## `check`, and loopback `serve` with real RFC 6455 WebSocket live reload in a
## clean temporary directory, with clean process and directory teardown.
## Zero test doubles.
import std/[
  unittest, json, net, base64, httpclient, times, monotimes, random, algorithm,
  posix
]
import isonim_blog
import isonim/server/static_dist_dev_server
import ./site_helpers

const testRevision = "0123456789abcdef0123456789abcdef01234567"

proc freePort(): int =
  ## A loopback port the kernel just allocated; the server binds it right after.
  let socket = newSocket()
  socket.bindAddr(Port(0), "127.0.0.1")
  result = socket.getLocalAddr()[1].int
  socket.close()

proc httpGet(port: int; path: string): tuple[status: int, body: string] =
  let client = newHttpClient(timeout = 10_000)
  defer: client.close()
  let response = client.request("http://127.0.0.1:" & $port & path)
  (response.code.int, response.body)

type LiveReload = object
  socket: Socket

proc connectLiveReload(port: int): LiveReload =
  ## Open the live-reload WebSocket and verify the RFC 6455 §4.2.2 handshake.
  var raw = newString(16)
  for c in raw.mitems: c = char(rand(255))
  let key = base64.encode(raw)
  result.socket = newSocket()
  result.socket.connect("127.0.0.1", Port(port), timeout = 10_000)
  result.socket.send(
    "GET /__isonim_livereload HTTP/1.1\r\nHost: 127.0.0.1:" & $port &
    "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: " & key &
    "\r\nSec-WebSocket-Version: 13\r\n\r\n"
  )
  var response = ""
  while not response.endsWith("\r\n\r\n"):
    response.add result.socket.recv(1, timeout = 10_000)
  doAssert response.startsWith("HTTP/1.1 101"), response
  doAssert ("Sec-WebSocket-Accept: " & wsAcceptKey(key)) in response, response

proc nextMessage(live: LiveReload; timeoutMs: int): string =
  ## Read the next unmasked text frame's payload, or "" on timeout.
  try:
    let header = live.socket.recv(2, timeout = timeoutMs)
    if header.len < 2: return ""
    doAssert header[0] == chr(0x81), "expected one unmasked text frame"
    let length = header[1].ord
    doAssert length < 126, "unexpectedly long frame"
    live.socket.recv(length, timeout = 10_000)
  except TimeoutError:
    ""

proc waitFor(condition: proc(): bool; seconds: int): bool =
  let deadline = getMonoTime() + initDuration(seconds = seconds)
  while getMonoTime() < deadline:
    if condition(): return true
    sleep(200)
  false

proc stylesheetHrefs(page: string): seq[string] =
  for el in htmlElements(page, "link"):
    if el.getOrDefault("rel", "") == "stylesheet":
      result.add el.getOrDefault("href", "")

proc runSmoke() =
  randomize()
  suite "macOS end-to-end smoke":
    test "new site, build, check, and loopback serve with live reload":
      let work = createTempDir("isonim-blog-macos-smoke-", "")
      defer:
        if dirExists(work): removeDir(work)

      let cli = compileCli(work)
      let site = work / "smoke-blog"
      let cliEnv = [("ISONIM_BLOG_REVISION", testRevision)]

      # 1. Scaffold a fresh site with the real compiled CLI.
      let before = todayIn("UTC")
      let created = runProcess(cli, ["new", "site", site], cwd = work,
        extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
      let after = todayIn("UTC")
      checkpoint created.output
      check created.code == 0

      for rel in [".gitignore", "Justfile", "flake.nix", "repro.nim", "site.toml"]:
        checkpoint "scaffolded file: " & rel
        check fileExists(site / rel)
        check getFileSize(site / rel) > 0

      var postFiles: seq[string]
      for rel in walkDirRec(site / "posts", relative = true):
        postFiles.add rel.replace('\\', '/')
      postFiles.sort()
      check postFiles.len == 1
      check postFiles[0] in [before & "-hello-world.md", after & "-hello-world.md"]
      let samplePostPath = site / "posts" / postFiles[0]
      check readFile(samplePostPath).contains("Hello, world")
      check readFile(samplePostPath).contains("This is the first post.")

      # 2. Build into public/ and verify HTML, CSS assets, feeds, sitemap,
      #    build metadata, zero executable/external scripts, and `check`.
      let built = runProcess(cli, ["build"], cwd = site,
        extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
      checkpoint built.output
      check built.code == 0

      let homePath = site / "public/index.html"
      let postPath = site / "public/posts/hello-world/index.html"
      check fileExists(homePath)
      check fileExists(postPath)
      let homeHtml = readFile(homePath)
      let postHtml = readFile(postPath)
      check homeHtml.contains("Hello, world")
      check homeHtml.contains("/posts/hello-world/")
      check postHtml.contains("Hello, world")
      check postHtml.contains("This is the first post.")

      let manifestPath = site / "public/asset-manifest.json"
      check fileExists(manifestPath)
      let manifest = parseFile(manifestPath)
      check manifest.kind == JObject
      let homeStyles = stylesheetHrefs(homePath)
      let postStyles = stylesheetHrefs(postPath)
      var cssCount = 0
      for key, val in manifest.pairs:
        if key.endsWith(".css"):
          inc cssCount
          let relAsset = val.getStr
          checkpoint "CSS asset: " & key & " -> " & relAsset
          check fileExists(site / "public" / relAsset)
          check getFileSize(site / "public" / relAsset) > 0
          check ("/" & relAsset) in homeStyles
          check ("/" & relAsset) in postStyles
      check cssCount >= 1

      for rel in ["feed.xml", "atom.xml", "sitemap.xml", "build.json"]:
        checkpoint "built artifact: " & rel
        check fileExists(site / "public" / rel)
        check getFileSize(site / "public" / rel) > 0
      check parseFile(site / "public/build.json").kind == JObject

      var htmlCount = 0
      for rel in walkDirRec(site / "public", relative = true):
        if not rel.endsWith(".html"): continue
        inc htmlCount
        for el in htmlElements(site / "public" / rel, "script"):
          checkpoint rel & " script element: " & $el
          check not el.hasKey("src")
          check el.getOrDefault("type", "") == "application/ld+json"
      check htmlCount >= 2

      let checked = runProcess(cli, ["check"], cwd = site,
        extraEnv = cliEnv, removeEnv = ["SOURCE_DATE_EPOCH"])
      checkpoint checked.output
      check checked.code == 0
      check " 0 errors" in checked.output

      # 3. Serve on loopback (127.0.0.1, OS-allocated free port), verify
      #    live reload over RFC 6455 WebSocket on a real Markdown edit, and
      #    verify clean server shutdown with zero leaked processes.
      let port = freePort()
      let serveEnv = newStringTable(modeCaseSensitive)
      for key, value in envPairs(): serveEnv[key] = value
      if serveEnv.hasKey("SOURCE_DATE_EPOCH"): serveEnv.del("SOURCE_DATE_EPOCH")
      serveEnv["ISONIM_BLOG_REVISION"] = testRevision

      let server = startProcess(cli, workingDir = site,
        args = ["serve", "--port", $port], env = serveEnv,
        options = {poStdErrToStdOut})
      let serverPid = server.processID()
      var serverStopped = false
      proc stopServer() =
        if not serverStopped:
          serverStopped = true
          server.terminate()
          discard server.waitForExit()
          server.close()
      defer: stopServer()

      check waitFor(proc(): bool =
        try: httpGet(port, "/posts/hello-world/").status == 200
        except CatchableError: false, 300)

      let first = httpGet(port, "/posts/hello-world/")
      check first.status == 200
      check first.body.contains("This is the first post.")
      check first.body.contains("/__isonim_livereload")
      check not readFile(postPath).contains("__isonim_livereload")

      let live = connectLiveReload(port)
      var wsClosed = false
      proc closeWs() =
        if not wsClosed:
          wsClosed = true
          live.socket.close()
      defer: closeWs()
      check live.nextMessage(500) == ""

      const marker = "Verified live reload marker on macOS."
      writeFile(samplePostPath, readFile(samplePostPath) & "\n" & marker & "\n")
      check live.nextMessage(120_000) == "reload"
      check live.nextMessage(2_000) == ""

      let edited = httpGet(port, "/posts/hello-world/")
      check edited.status == 200
      check edited.body != first.body
      check edited.body.contains(marker)
      check readFile(site / "public/feed.xml").contains(marker)

      closeWs()

      serverStopped = true
      server.terminate()
      discard server.waitForExit()
      check not server.running()
      server.close()
      when defined(posix):
        check posix.kill(Pid(serverPid), 0) == -1
        check posix.errno == ESRCH

      removeDir(work)
      check not dirExists(work)

when isMainModule:
  when not defined(macosx):
    stderr.writeLine("macos_smoke requires macOS (current OS: " & hostOS & ")")
    quit(1)
  else:
    runSmoke()
