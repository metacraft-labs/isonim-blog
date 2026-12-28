## Real default export and actual Nim-JS island compilation. No fake bundles.
import std/[unittest, json, sequtils]
import isonim_blog/model
import isonim_blog/[html_checks, runtime]
import isonim/static/[scripts, assets, csp]
import ./site_helpers

suite "script policy":
  test "every default page is script-free except JSON-LD; islands produce one hashed bundle":
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let binary = compileSite(root)
    let output = root / "public"
    discard runSite(binary, root, output)
    var pages = 0
    for file in inputFiles(output):
      if file.endsWith(".html"):
        inc pages
        let html = readFile(file)
        check executableScripts(html).len == 0
        for script in scriptElements(html): check script.attr("type") == "application/ld+json"
        check eventHandlerAttributes(html).len == 0
    # 8 content pages and 9 generated listings (3 index pages, 2 tags,
    # 2 categories, 2 years).
    check pages == 17
    # Negative control: the islands fixture's layout and island module (the
    # actual IsoNim DSL and hydration API on both halves) replace page.nim.
    let islandsSite = repoRoot / "tests/fixtures/islands-site"
    copyFile(islandsSite / "includes/counter.nim", root / "includes/counter.nim")
    copyFile(islandsSite / "layouts/page.nim", root / "layouts/page.nim")
    writeFile(root / "site.toml", readFile(root / "site.toml").replace("scripts = \"none\"", "scripts = \"islands\""))
    let islandBinary = compileSite(root)
    let declarations = parseJson(runTool(islandBinary, ["--islands"]))
    check declarations == %*[{"module": "includes/counter", "selector": "#counter"}]
    let source = generateBundle(root / "build/program", declarations)
    let bundle = root / "build/islands.js"
    var args = @["js", "--hints:off", "--out:" & bundle, "--nimcache:" & root / "build/nimcache-js"]
    for path in sourcePaths(): args.add "--path:" & path
    args.add source
    discard runTool(findExe("nim"), args)
    discard runTool(findExe("node"), ["--check", bundle])
    discard runSite(islandBinary, root, output, @["--bundle", bundle])
    let expected = "assets/" & hashedAssetName("islands.js", readFile(bundle))
    check fileExists(output / expected)
    check readFile(output / expected) == readFile(bundle)
    let jsFiles = inputFiles(output).filterIt(it.endsWith(".js"))
    check jsFiles.len == 1
    let scripts = executableScripts(readFile(output / "about/index.html"))
    check scripts == @["<script src=\"/" & expected & "\" defer>"]
    check readFile(output / "about/index.html").contains("data-hk=\"counter-1\"")
    # The bundle is on the site, so 'self' allows it: a path alone is not a
    # CSP source expression, and browsers would ignore it and block the
    # bundle. A script can make requests, so connect-src is 'self'.
    let islandHeaders = readFile(output / "_headers")
    check islandHeaders.contains("; script-src 'self'; style-src 'self';")
    check islandHeaders.contains("; connect-src 'self';")
    check not islandHeaders.contains(expected)
    # A hand-authored script cannot evade the default policy.
    writeFile(root / "site.toml", readFile(root / "site.toml").replace("scripts = \"islands\"", "scripts = \"none\""))
    writeFile(root / "layouts/page.nim", """import isonim_blog/model
proc layout*(page: Page; site: Site; content: string): string = "<SCRIPT type=\"application/json\">{}</SCRIPT>"
""")
    let bad = compileSite(root)
    try:
      discard runSite(bad, root, output)
      check false
    except BlogError as cause:
      check cause.msg.contains("a layout emitted an undeclared script or data block")

suite "content security policy":
  test "the policy starts from default-src 'none' and allows only what pages load":
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let output = root / "public"
    discard runSite(compileSite(root), root, output)
    # The whole default policy: no 'unsafe-inline', framing refused, forms
    # and <base> kept on the site, nothing a script-free page cannot use.
    check readFile(output / "_headers").endsWith("/*\n  Content-Security-Policy: default-src 'none'; " &
      "script-src 'none'; style-src 'self'; img-src 'self' data:; font-src 'self'; media-src 'self'; " &
      "manifest-src 'self'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'\n")
    # The policy as the build composes it for other script sets.
    let snippet = "console.log(1)"
    let analytics = blogContentSecurityPolicy([inlineScript(snippet, role = srAnalytics)], [])
    check analytics.contains("; script-src " & cspHashSource(snippet) & "; ")
    check analytics.contains("; connect-src 'self'; ")
    let beacon = blogContentSecurityPolicy([externalScript("https://stats.example/beacon.js"),
      externalScript("/assets/islands.0123456789.js"), externalScript("/js/local.js")],
      ["https://cdn.example", "https://img.example:8443"])
    check beacon.contains("; script-src https://stats.example/beacon.js 'self'; ")
    check beacon.contains("; img-src 'self' data: https://cdn.example https://img.example:8443; ")
    for policy in [analytics, beacon]:
      check policy.startsWith("default-src 'none'; ")
      check policy.endsWith("; base-uri 'self'; form-action 'self'; frame-ancestors 'none'")
      check "unsafe-inline" notin policy
      check "/assets/" notin policy

  test "style elements are found with their exact text, outside comments and scripts":
    let (styles, rest) = styleElements("<p title=\"a>b <style>\">x</p><!-- <style>no</style> -->" &
      "<STYLE media=\"print\">a > b { content: \"&amp;\" }\r\n</style >y" &
      "<script type=\"application/ld+json\">\"</style><style>\"</script>" &
      "<svg><style>c {}</style><style/></svg><style>d {}</STYLE>")
    check styles == @[StyleElement(body: "a > b { content: \"&amp;\" }\r\n"),
      StyleElement(body: "c {}", foreign: true), StyleElement(body: "", foreign: true),
      StyleElement(body: "d {}")]
    check rest == "<p title=\"a>b <style>\">x</p><!-- <style>no</style> -->y" &
      "<script type=\"application/ld+json\">\"</style><style>\"</script><svg></svg>"
    # `</styles` does not end the element; an unterminated one runs to the end.
    check styleElements("<style>a</styles>b</style>").styles == @[StyleElement(body: "a</styles>b")]
    check styleElements("<style>a</style").styles == @[StyleElement(body: "a</style")]
    check styleElements("<p>no style</p>") == (styles: newSeq[StyleElement](), rest: "<p>no style</p>")

  test "a <style> element is allowed by its hash; a style attribute fails the build":
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let output = root / "public"
    # Positive control: the fixture's own layouts carry no inline CSS, and
    # its policy carries no hash.
    discard runSite(compileSite(root), root, output)
    check inlineStyles(readFile(output / "about/index.html")).len == 0
    check "sha256-" notin readFile(output / "_headers")
    proc pageLayout(markup: string) =
      writeFile(root / "layouts/page.nim", "import isonim_blog/model\n" &
        "proc layout*(page: Page; site: Site; content: string): string = \"" & markup & "\" & content\n")

    # A <style> element, in HTML and in inline SVG, builds; its text (line
    # endings as the browser's parser leaves them) is hashed into style-src.
    pageLayout("<style>p { color: red }\\r\\n</style><svg width=\\\"1\\\" height=\\\"1\\\">" &
      "<style>rect { fill: red }</style><rect/></svg>")
    discard runSite(compileSite(root), root, output)
    check readFile(output / "about/index.html").contains("<style>p { color: red }\r\n</style>")
    let headers = readFile(output / "_headers")
    let styled = "; style-src 'self' " & cspHashSource("p { color: red }\n") & " " &
      cspHashSource("rect { fill: red }") & "; "
    check headers.contains(styled)
    # Posts do not use the page layout, so they keep the plain policy and
    # each page gets its own rule.
    check headers.contains("; style-src 'self'; img-src ")
    check not headers.contains("/*\n  Content-Security-Policy:")
    check headers.contains("/about/\n  Content-Security-Policy: default-src 'none'; script-src 'none'" & styled)

    for (markup, message) in [
        ("<p style=\\\"color: red\\\">Red</p>", "a layout emitted inline CSS (<p style>), which the " &
          "Content-Security-Policy blocks; move it into a stylesheet under assets/ or a <style> element"),
        ("<style>p {}</style><svg width=\\\"1\\\" height=\\\"1\\\"><rect STYLE=\\\"fill: red\\\"/></svg>",
          "a layout emitted inline CSS (<rect style>)"),
        ("<svg width=\\\"1\\\" height=\\\"1\\\"><style>rect::after { content: \\\"&amp;\\\" }</style></svg>",
          "a layout emitted a <style> element whose text the Content-Security-Policy cannot allow by its hash")]:
      checkpoint markup
      pageLayout(markup)
      let binary = compileSite(root)
      try:
        discard runSite(binary, root, output)
        check false
      except BlogError as cause:
        # The first page the page layout renders is named (about, index or a note).
        check cause.msg.contains(".md: " & message)

suite "analytics origins and other policy checks":
  test "built-in analytics providers put their vendor's origins in the policy":
    proc policy(table: JsonNode; scripts: seq[PageScript] = @[]): string =
      let setup = parseAnalytics(table)
      blogContentSecurityPolicy(scripts & setup.scripts, ["https://cdn.example"], [], setup,
        ownOrigin = "https://blog.example")
    let tail = "base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
    check policy(%*{"provider": "cloudflare", "token": "abc"}) == "default-src 'none'; " &
      "script-src https://static.cloudflareinsights.com; style-src 'self'; " &
      "img-src 'self' data: https://cdn.example; font-src 'self'; media-src 'self'; manifest-src 'self'; " &
      "connect-src 'self' https://cloudflareinsights.com; " & tail
    let plausible = parseAnalytics(%*{"provider": "plausible", "src": "https://plausible.io/js/pa-x.js"})
    check policy(%*{"provider": "plausible", "src": "https://plausible.io/js/pa-x.js"}) == "default-src 'none'; " &
      "script-src https://plausible.io " & cspHashSource(plausible.scripts[1].body) & "; style-src 'self'; " &
      "img-src 'self' data: https://cdn.example; font-src 'self'; media-src 'self'; manifest-src 'self'; " &
      "connect-src 'self' https://plausible.io; " & tail
    let google = parseAnalytics(%*{"provider": "google", "id": "G-ABC123"})
    check policy(%*{"provider": "google", "id": "G-ABC123"}) == "default-src 'none'; " &
      "script-src https://www.googletagmanager.com " & cspHashSource(google.scripts[1].body) & "; " &
      "style-src 'self'; img-src 'self' data: https://cdn.example https://www.googletagmanager.com " &
      "https://*.google-analytics.com; font-src 'self'; media-src 'self'; manifest-src 'self'; " &
      "connect-src 'self' https://www.googletagmanager.com https://*.google-analytics.com https://*.google.com; " & tail
    # connect_origins follow the vendor's, without duplicates and without
    # the site's own origin, which 'self' covers; the islands bundle stays
    # 'self' and a beacon's URL is still its source.
    check policy(%*{"provider": "beacon", "src": "https://stats.example/b.js",
      "connect_origins": ["https://collect.example", "https://blog.example"]},
      @[externalScript("/assets/islands.0123456789.js")]).contains(
      "; script-src 'self' https://stats.example/b.js; ")
    check policy(%*{"provider": "beacon", "src": "https://stats.example/b.js",
      "connect_origins": ["https://collect.example", "https://blog.example"]}).contains(
      "; connect-src 'self' https://collect.example; ")
    check policy(%*{"provider": "cloudflare", "token": "abc",
      "connect_origins": ["https://cloudflareinsights.com", "https://more.example"]}).contains(
      "; connect-src 'self' https://cloudflareinsights.com https://more.example; ")
    # Positive control: without analytics nothing is added.
    check policy(newJObject()) == "default-src 'none'; script-src 'none'; style-src 'self'; " &
      "img-src 'self' data: https://cdn.example; font-src 'self'; media-src 'self'; manifest-src 'self'; " & tail

  test "a beacon src cannot add a script-src source or another directive":
    # parseAnalytics refuses a src that is not a root-relative path or an
    # https URL with a host, including one that would inject a directive.
    proc rejected(src: string): string =
      try:
        discard parseConfig(%*{"title": "N", "output": {"analytics": {"provider": "beacon", "src": src}}})
        ""
      except BlogError as cause: cause.msg
    for src in ["https://x/a.js; script-src 'unsafe-inline'", "https://stats.example/a.js evil",
        "'unsafe-inline'", "http://stats.example/beacon.js", "javascript:alert(1)"]:
      checkpoint src
      let message = rejected(src)
      check message.startsWith("output.analytics.src must be a root-relative path")
      check src in message
    # A valid https URL is exactly one script-src source. A query cannot be a
    # path-part, so that source is the origin; a path on the site is 'self'.
    # Replacing that source, and the connect-src a script adds, leaves the
    # script-free policy: nothing else moves.
    let plain = blogContentSecurityPolicy([], [])
    for (src, source) in [("https://stats.example/beacon.js", "https://stats.example/beacon.js"),
        ("https://stats.example/beacon.js?v=1", "https://stats.example"), ("/beacon.js", "'self'"),
        ("HTTPS://Stats.Example:443/b%3B.js", "https://stats.example/b%3B.js"),
        ("https://stats.example:8443/a.js#x", "https://stats.example:8443"),
        ("https://stats.example/a\xEF\xBC\x9B.js", "https://stats.example")]:
      checkpoint src
      let setup = parseAnalytics(%*{"provider": "beacon", "src": src})
      let emitted = blogContentSecurityPolicy(setup.scripts, [], [], setup)
      check emitted.count("script-src") == 1
      check ("; script-src " & source & "; ") in emitted
      check "unsafe-inline" notin emitted
      check emitted.replace("; script-src " & source & "; ", "; script-src 'none'; ").replace(
        "; connect-src 'self'; ", "; ") == plain

  test "a site with a built-in provider builds with its script and the policy allowing it":
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    writeFile(root / "site.toml", readFile(root / "site.toml") &
      "\n[output.analytics]\nprovider = \"google\"\nid = \"G-TEST123\"\n" &
      "connect_origins = [\"https://collect.example\"]\n")
    let output = root / "public"
    discard runSite(compileSite(root), root, output)
    let page = readFile(output / "about/index.html")
    check executableScripts(page) == @[
      "<script src=\"https://www.googletagmanager.com/gtag/js?id=G-TEST123\" defer>", "<script>"]
    let setup = parseAnalytics(%*{"provider": "google", "id": "G-TEST123"})
    check page.contains("<script>" & setup.scripts[1].body & "</script>")
    let headers = readFile(output / "_headers")
    check headers.contains("/*\n  Content-Security-Policy: default-src 'none'; script-src " &
      "https://www.googletagmanager.com " & cspHashSource(setup.scripts[1].body) & "; ")
    check headers.contains("; connect-src 'self' https://www.googletagmanager.com " &
      "https://*.google-analytics.com https://*.google.com https://collect.example; ")
    check "gtag/js?id" notin headers

  test "a stylesheet linked from another origin fails the build naming the page and element":
    check isForeignReference("https://fonts.example/css", "https://blog.example")
    check isForeignReference("//fonts.example/css", "https://blog.example")
    check isForeignReference("HTTP://blog.example/x.css", "https://blog.example")
    check isForeignReference("ftp://blog.example/x.css", "https://blog.example")
    check not isForeignReference("https://Blog.Example:443/x.css", "https://blog.example")
    check not isForeignReference("/assets/x.css", "https://blog.example")
    check not isForeignReference("x.css", "https://blog.example")
    check not isForeignReference("a/b:c.css", "https://blog.example")
    check not isForeignReference("data:text/css,p{}", "https://blog.example")
    check externalStylesheets("<link rel=\"stylesheet\" href=\"/assets/a.css\">" &
      "<LINK REL=\"Alternate StyleSheet\" HREF=\"https://cdn.example/b.css\">" &
      "<link rel=\"preconnect\" href=\"https://cdn.example\">" &
      "<!-- <link rel=\"stylesheet\" href=\"https://no.example/c.css\"> -->" &
      "<link rel=\"stylesheet\" href=\"//cdn.example/d.css\">", "https://blog.example") ==
      @["<link rel=\"Alternate StyleSheet\" href=\"https://cdn.example/b.css\">",
        "<link rel=\"stylesheet\" href=\"//cdn.example/d.css\">"]
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let output = root / "public"
    proc pageLayout(markup: string) =
      writeFile(root / "layouts/page.nim", "import isonim_blog/model\n" &
        "proc layout*(page: Page; site: Site; content: string): string = \"" & markup & "\" & content\n")
    # Positive control: a stylesheet on the site, by path or by the site's
    # own absolute URL, builds.
    pageLayout("<link rel=\\\"stylesheet\\\" href=\\\"/assets/site.css\\\">" &
      "<link rel=\\\"stylesheet\\\" href=\\\"https://example.org/assets/site.css\\\">")
    discard runSite(compileSite(root), root, output)
    for href in ["https://fonts.example/css2?family=X", "//fonts.example/css"]:
      checkpoint href
      pageLayout("<link rel=\\\"stylesheet\\\" href=\\\"" & href & "\\\">")
      try:
        discard runSite(compileSite(root), root, output)
        check false
      except BlogError as cause:
        check cause.msg.contains(".md: a layout links a stylesheet on another origin (<link rel=\"stylesheet\" " &
          "href=\"" & href & "\">), which the Content-Security-Policy (style-src 'self') blocks")

  test "CSS @import and url() targets are found as CSS tokenizes them":
    check cssReferences("""@import "https://a.example/x.css" screen;
      @IMPORT url( 'b.css' );
      /* url(https://comment.example/) @import "no.css"; */
      .a { background: url(https://c.example/i.png) no-repeat, URL("//d.example/j.png"); }
      .b { content: "url(https://string.example/)"; mask: url( e\2e png ) }
      @font-face { src: url(data:font/woff2;base64,AAAA) format("woff2"), url(f.woff2) }
      .c::after { content: '@import "x"'; }""") == @[
      CssReference(kind: "@import", target: "https://a.example/x.css"),
      CssReference(kind: "@import", target: "b.css"),
      CssReference(kind: "url()", target: "https://c.example/i.png"),
      CssReference(kind: "url()", target: "//d.example/j.png"),
      CssReference(kind: "url()", target: "e.png"),
      CssReference(kind: "url()", target: "data:font/woff2;base64,AAAA"),
      CssReference(kind: "url()", target: "f.woff2")]
    check cssReferences("a { b: c }").len == 0
    check cssReferences("@import 'unterminated").len == 1

  test "a _headers line over 2,000 characters is reported with its rule's path":
    let short = "/*\n  X-A: b\n/about/\n  Content-Security-Policy: " & "x".repeat(1970) & "\n"
    check longHeaderLines(short).len == 0
    let long = "# comment\n/*\n  X-A: b\n/about/\n  Content-Security-Policy: " & "x".repeat(1974) & "\n/b/\n  Y: z\n"
    check longHeaderLines(long) == @[(path: "/about/", length: 2001)]
    # Characters, not bytes: 1,999 two-byte characters fit.
    check longHeaderLines("/*\n" & "é".repeat(1999) & "\n").len == 0
    let root = fixtureCopy()
    defer: removeDir(root)
    putEnv("SOURCE_DATE_EPOCH", "1704067200")
    defer: delEnv("SOURCE_DATE_EPOCH")
    let output = root / "public"
    # Positive control: the fixture's policy line is far shorter.
    check "a line of the rule" notin runSite(compileSite(root), root, output)
    var origins: seq[string]
    for i in 1 .. 80: origins.add "\"https://images-" & $i & ".cdn.example\""
    writeFile(root / "site.toml", readFile(root / "site.toml") &
      "\n[images]\nremote_origins = [" & origins.join(", ") & "]\n")
    let log = runSite(compileSite(root), root, output)
    var longest = 0
    for line in readFile(output / "_headers").splitLines(): longest = max(longest, line.len)
    check longest > 2000
    check log.contains("warning: _headers: a line of the rule for /* is " & $longest &
      " characters long; Cloudflare Pages accepts at most 2000")
