## An analytics beacon that sends its data to another origin works under the
## Content-Security-Policy the build generates, in a real browser
## (`just test-theme-controls` runs it, beside the kit's browser controls).
##
## The generic example site's real site program is compiled here; the
## browser half (`analytics_browser.mjs`) builds it twice with a `beacon`
## analytics provider on a stand-in analytics origin (a loopback HTTPS server
## of its own: a fake vendor, justified in that file's header, because a
## test must never contact a real one; the beacon `src` has to be `https`),
## serves each build with its
## `_headers` applied as Cloudflare Pages applies them, and opens a page in
## the dev shell's pinned Playwright Chromium:
##
## * with `connect_origins` naming the stand-in, the beacon's request must
##   arrive and the browser must report no policy violation;
## * without it (the control), the browser must block the request
##   (`connect-src`) and the stand-in must receive nothing. Without this
##   control, a stand-in the policy did not govern would look like a pass.
##
## No other test doubles: real builds, real Chromium.
import std/[unittest, json, strutils]
import ./site_helpers

const page = "posts/first/"

suite "analytics under the generated policy, in Chromium":
  test "a beacon posts to its connect_origins origin; without it the browser blocks the request":
    let node = findExe("node")
    doAssert node.len > 0, "node is not on PATH: run this in nix develop"
    doAssert getEnv("PLAYWRIGHT_CORE_PATH").len > 0, "PLAYWRIGHT_CORE_PATH is not set: run this in nix develop"
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let program = compileSite(root)
    let run = runProcess(node, [repoRoot / "tests/analytics_browser.mjs"],
      input = $(%*{"program": program, "root": root, "page": page}))
    check run.code == 0
    if run.code != 0: echo run.output
    let lines = run.output.strip().splitLines()
    let cases = parseJson(lines[^1])["cases"]
    check cases.len == 2
    let allowed = cases[0]
    let blocked = cases[1]
    let vendor = allowed["vendorOrigin"].getStr
    check vendor.startsWith("https://127.0.0.1:")
    # The page was served with the policy the build wrote, which lists the
    # stand-in for the script and for its requests.
    for item in [allowed, blocked]:
      check item["policy"].getStr.len > 0
      check "Content-Security-Policy: " & item["policy"].getStr == item["policyInFile"].getStr
      check ("script-src " & vendor & "/beacon.js;") in item["policy"].getStr
    check ("connect-src 'self' " & vendor & ";") in allowed["policy"].getStr
    check ("connect-src 'self';") in blocked["policy"].getStr
    # With connect_origins the request arrives and nothing is blocked.
    check allowed["received"].getInt >= 1
    check allowed["violations"].len == 0
    # Control: the same beacon without it is blocked by the browser.
    check blocked["received"].getInt == 0
    var directives: seq[string]
    for violation in blocked["violations"]: directives.add violation.getStr
    check ("connect-src " & vendor & "/collect") in directives
    if allowed["violations"].len > 0 or blocked["received"].getInt > 0: echo run.output
