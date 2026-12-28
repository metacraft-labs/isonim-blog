## Grep gate: no retired asynchronous IsoNim API in this repository. Reads
## the checkout's files; no doubles.
##
## IsoNim answers asynchronous questions with async values
## (`isonim/services/async_value`): they drop the answer of a replaced
## question, derive loading and pending from what has arrived, and end with
## their owner. The older resource, suspense and transition API is
## deprecated. A static blog renders at build time and keeps no client
## state, so neither has a place here; this gate keeps that true:
##
##  1. No Nim file mentions the old resource, suspense or transition API
##     (`createResource`, `createDeferredResource`, `createServerResource`,
##     `ResourceState`, `SuspenseContext`, `newSuspenseContext`,
##     `useTransition`, `startTransition`, or an import of
##     `isonim/core/resource`, `suspense` or `transition`). This includes the
##     site templates `new site` writes, which are string literals in
##     `src/isonim_blog/scaffold.nim`.
##  2. No code in `src/`, `themes/` or `examples/` keeps a generation counter
##     (an identifier named `gen`, `generation`, `epoch` or ending in
##     `Generation`, `Gen` or `Epoch` that is incremented) or a stale guard
##     comparing against one, a hand-written loading flag (a `createSignal`
##     named loading, pending, busy, fetching or in flight, or one holding an
##     `AsyncState`), or a phase enum (an enum named `*Phase`, `*State`,
##     `*Status` or `*Stage` with a loading, pending, fetching, in-flight,
##     awaiting, waiting or refreshing member): the wiring an async value
##     replaces. Tests and their fixture sites are checked for rule 1 only.
##
## The rules and the list of retired names are IsoNim's
## (`isonim/testing/legacy_api_gate`, whose module documentation states each
## one), so this gate follows that list when it changes. Text after a `#` (a
## comment) is ignored, as are string literals for rule 2. This file is not
## scanned: it spells the names it looks for.
##
## Vacuity: the first suite runs the scanner over planted snippets and
## requires each rule to fire on its snippet and stay quiet on a clean one,
## and the last case requires the tree scan to have read the library, the
## shipped theme, the example site and the tests, so a scanner that silently
## matches nothing fails here rather than passing the real tree.

import std/[os, strutils, unittest]
import isonim/testing/legacy_api_gate

proc scan(file, text: string; product: bool): seq[LegacyApiFinding] =
  scanSource(file, text, product)

proc repoRoot(): string = currentSourcePath().parentDir.parentDir

proc scanRepo(): LegacyApiScan =
  ## The Nim sources: the library, the shipped theme and the example site
  ## under both rules; the tests and their fixture sites under rule 1.
  ## `minFiles` sits a little under today's counts (19, 9, 5 and 34), so
  ## removing a module does not trip it but losing a directory does.
  scanSite(repoRoot(),
    [
      ScanRoot(dir: "src", product: true, minFiles: 15),
      ScanRoot(dir: "themes", product: true, minFiles: 8),
      ScanRoot(dir: "examples", product: true, minFiles: 4),
      ScanRoot(dir: "tests", product: false, minFiles: 25),
    ],
    required = ["src/isonim_blog/runtime.nim", "src/isonim_blog/scaffold.nim",
                "themes/minimal/layouts/base.nim", "examples/basic/layouts/base.nim",
                "tests/fixtures/islands-site/includes/counter.nim"],
    skipFiles = [currentSourcePath()])

suite "no_legacy_apis -- the scanner sees what it must (vacuity)":
  test "each rule fires on its planted use":
    check scan("x.nim", "let r = createResource(fetchIt)", false).len == 1
    check scan("x.nim", "import isonim/core/suspense", false).len == 1
    check scan("x.nim", "  startTransition(proc() = discard)", false).len == 1
    # A template `new site` writes is a multi-line string literal, as in
    # scaffold.nim; rule 1 still sees the lines it would write.
    let scaffolded = "const layout = \"\"\"\nimport isonim/core/resource\n" &
      "let r = createResource(load)\n\"\"\"\n"
    check scan("x.nim", scaffolded, true).len == 2
    let counter = "proc onInput(d: var Debouncer): int =\n  inc d.gen\n  d.gen\n" &
      "proc shouldFire(d: Debouncer; token: int): bool =\n  token == d.gen\n"
    let found = scan("x.nim", counter, true)
    check found.len == 2
    check found[0].rule == "generation-counter"
    check found[1].rule == "generation-guard"
    check scan("x.nim", "let isLoading = createSignal(false)", true)[0].rule == "loading-flag"
    let phase = "type\n  LoadPhase* = enum\n    lpIdle, lpLoading, lpReady\n"
    check scan("x.nim", phase, true)[0].rule == "phase-enum LoadPhase"

  test "clean code, comments and test-only rule 2 stay quiet":
    check scan("x.nim", "# createResource was the old way", false).len == 0
    check scan("x.nim", "let gen = 3\nlet q = createSignal(\"\")", true).len == 0
    check scan("x.nim", "inc d.gen", false).len == 0 # rule 2 is not checked in tests
    check scan("x.nim", "type PageKind* = enum pkContent, pkList", true).len == 0
    check scan("x.nim", "echo \"inc gen\"", true).len == 0

suite "no_legacy_apis -- the checkout":
  test "no old resource/suspense/transition API and no hand-written async wiring":
    let findings = scanRepo().findings
    for f in findings: checkpoint $f
    check findings.len == 0

  test "the scan covers the repository (a scan that reads nothing would pass)":
    let scanned = scanRepo()
    for g in scanned.coverageGaps: checkpoint g
    check scanned.coverageGaps.len == 0
    var files = 0
    for path in walkDirRec(repoRoot() / "src"):
      if path.endsWith(".nim"): inc files
    check files >= 15
    check "themes/minimal/og.svg.nim" in scanned.files
    check "tests/test_no_legacy_apis.nim" notin scanned.files
