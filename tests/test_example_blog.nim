# SPDX-License-Identifier: Apache-2.0
# Copyright (c) Metacraft Labs Ltd.

## The example site, `examples/blog/`, end to end: `isonim-blog build` and
## `isonim-blog check` through the real command dispatcher, the real Nim
## compiler, KaTeX, D2, Graphviz, libvips and resvg (the dev shell and the
## package build inject them), and the real filesystem. No test doubles.
##
## The example is the site the documentation points readers to. Each
## feature it shows is asserted here in the built output, by markup that only
## that feature produces: if a feature stops working, or the example stops
## using it, this suite fails. A second build with drafts and future posts
## checks the preview, and a third without the site's og.svg.nim checks
## that the site's card template replaced the theme's.
import std/[unittest, json, sequtils]
import isonim_blog
import ./site_helpers

for variable in ["ISONIM_BLOG_KATEX", "ISONIM_BLOG_D2", "ISONIM_BLOG_DOT",
    "ISONIM_BLOG_VIPS", "ISONIM_BLOG_RESVG", "ISONIM_BLOG_OG_FONTS"]:
  doAssert getEnv(variable).len > 0, variable & " is not set; run the suite in nix develop"

const exampleRoot = repoRoot / "examples/blog"
# A fixed build clock: the scheduled post (2099) stays future, every other
# post is published, and the same files give the same bytes.
const clock = "2026-06-01T00:00:00Z"
putEnv("SOURCE_DATE_EPOCH", "1780272000")

proc inSite(root: string; args: varargs[string]): CliResult =
  let previous = getCurrentDir()
  setCurrentDir(root)
  defer: setCurrentDir(previous)
  runCli(@args)

proc exampleCopy(): string =
  ## A copy, so the build's `public/` and `build/` never land in the checkout.
  result = createTempDir("isonim-blog-example-", "")
  copyDir(exampleRoot, result)

let root = exampleCopy()
let built = inSite(root, "build", "--now", clock)
let output = root / "public"
let preview = inSite(root, "build", "--now", clock, "--drafts", "--future", "--out", "preview")

proc page(path: string): string =
  let file = output / path
  check fileExists(file)
  if fileExists(file): readFile(file) else: ""

suite "the example site":
  test "builds without errors, and every content kind is published":
    check built.exitCode == 0
    check built.error == ""
    checkpoint built.output & built.error
    for path in ["index.html", "about/index.html", "reading/index.html",
        "posts/index.html", "posts/page/2/index.html",
        "posts/welcome/index.html", "posts/a-tour-of-the-markdown/index.html",
        "posts/maths-and-diagrams/index.html", "posts/a-walk-in-pictures/index.html",
        "posts/moved-post/index.html",
        "notes/quick-tip/index.html", "notes/preview-tip/index.html",
        "tags/writing/index.html", "categories/guides/index.html",
        "2026/index.html", "2026/03/index.html", "build.json"]:
      checkpoint path
      check fileExists(output / path)

  test "drafts and scheduled posts are left out of a production build":
    # Not vacuous: the build published the posts around them.
    check fileExists(output / "posts/moved-post/index.html")
    check not dirExists(output / "posts/next-steps")
    check not dirExists(output / "posts/scheduled")
    check "next-steps" notin page("sitemap.xml")
    check not dirExists(output / "posts/unfinished")
    check "scheduled" notin page("feed.xml")

  test "the theme is the shipped minimal theme, found by its package name":
    let info = parseJson(page("build.json"))
    check info["components"][1]["revision"].getStr.startsWith("sha256-")
    let home = page("index.html")
    check "class=\"skip-link\"" in home
    check htmlElements(output / "index.html", "link").anyIt(
      it.getOrDefault("rel") == "stylesheet" and it.getOrDefault("href").startsWith("/assets/minimal."))
    # data/navigation.json reaches the theme's header; the about page's own
    # text links nowhere, so the link comes from the navigation.
    check "href=\"/reading/\"" in page("about/index.html")
    # wrap_code = true, a setting of the theme, reaches its layout.
    check "wrap-code" in home

  test "a home page from pages/index.md moves the paginated post list to /posts/":
    let list = page("posts/index.html")
    check "/posts/page/2/" in list
    check "A post that moved" in list
    check "This home page is" in page("index.html")

  test "Markdown: tables with captions, tasks, footnotes, quotes, asides, a directive, a contents list":
    let tour = page("posts/a-tour-of-the-markdown/index.html")
    check "<caption id=\"table_caption-2\">How three features are written</caption>" in tour
    check "<input type=\"checkbox\" disabled checked>" in tour
    check "role=\"doc-endnotes\"" in tour
    check "<del>struck-through text</del>" in tour
    check "<em>italic</em>" in tour
    check "<em>emphasised</em>" in tour
    check "<strong>bold</strong>" in tour
    check "<strong><em>bold italic</em></strong>" in tour
    check "<a href=\"https://example.com/reference/\" title=\"Reference guide\">reference link</a>" in tour
    check "<a href=\"https://commonmark.org/\">CommonMark</a>" in tour
    check "<a href=\"/posts/welcome/\">shortcut reference</a>" in tour
    check "[ref-guide]:" notin tour
    check "<hr>" in tour
    check "<li>Write the post<ul><li>Draft the outline</li><li>Add examples</li></ul></li>" in tour
    check "<li>Build the site<ol><li>Run <code>isonim-blog build</code></li><li>Check the output</li></ol></li>" in tour
    check "<blockquote>" in tour
    check tour.count("<aside>") == 2
    check "<aside><p>A warning is an aside too.</p></aside>" in tour
    # The site's own :::pullquote directive renders its body as a quotation
    # (an unregistered directive would be an aside).
    check "<blockquote><p>A pull quote comes from this site" in tour
    check "<blockquote><p>And a quotation can hold another.</p></blockquote>" in tour
    # A caption above a table, and a table named after its heading.
    check "<caption id=\"table_caption-1\">Where three features are written</caption>" in tour
    check "aria-label=\"Table: Tables\"" in tour
    # Bare addresses, a symbol reference, tilde and backtick fences, syntax
    # highlighting tokens, code titles, line highlights and diff marks.
    check "href=\"mailto:author@example.com\"" in tour
    check "href=\"http://www.example.com\"" in tour
    check "<code>greet</code>" in tour
    check tour.count("<pre tabindex=\"0\"><code class=\"language-nim\">") == 2
    check "<span class=\"tok-keyword\">proc</span> greet" in tour
    check "<span class=\"tok-string\">\"Hello, \"</span>" in tour
    check "<div class=\"code-block\"><div class=\"code-title\">greet.nim</div>" in tour
    check "<span class=\"code-line code-line-highlight\">  result = " in tour
    check "<div class=\"code-block\"><div class=\"code-title\">src/main.rs</div>" &
      "<pre tabindex=\"0\"><code class=\"language-rust\">" in tour
    check "<span class=\"code-line code-line-highlight code-line-added\">" &
      "+<span class=\"tok-keyword\">fn</span> main() { " &
      "<span class=\"tok-comment\">// greet</span></span>" in tour
    check "<span class=\"code-line code-line-removed\">" &
      "-<span class=\"tok-keyword\">let</span> count = " &
      "<span class=\"tok-number\">42</span>;</span>" in tour
    check "<span class=\"code-line\">  <span class=\"tok-keyword\">let</span> label = " &
      "<span class=\"tok-string\">\"hello\"</span>;</span>" in tour
    check " style=" notin tour
    check "A footnote can hold a second paragraph" in tour
    # toc: true puts a list of links to the headings before the content.
    check "<a href=\"#inline-text\">Inline text</a>" in tour
    check "id=\"inline-text\"" in tour
    # A link to another post's Markdown source becomes that post's URL.
    check "href=\"/posts/welcome/\"" in tour

  test "a series links its posts in reading order":
    # The last post of the series: the first is not its neighbour, so only
    # the series list links it, in series_order.
    check "<nav class=\"series-navigation\" aria-label=\"Series\"><p>Series: Getting started</p><ol>" &
      "<li><a href=\"/posts/a-tour-of-the-markdown/\">A tour of the Markdown</a></li>" &
      "<li><a href=\"/posts/maths-and-diagrams/\">Maths and diagrams</a></li>" &
      "<li class=\"series-current\" aria-current=\"page\">A walk in pictures</li></ol></nav>" in
      page("posts/a-walk-in-pictures/index.html")

  test "maths becomes MathML (with inline break points) and diagrams inline SVG, with no script":
    let maths = page("posts/maths-and-diagrams/index.html")
    check maths.count("<math") >= 4
    check "<mo form=\"infix\">=</mo></mrow><mrow>" in maths
    check "<mo form=\"infix\">+</mo></mrow><mrow>" in maths
    check "class=\"math-scroll\"" in maths
    check maths.count("class=\"isonim-diagram\"") == 2
    check "$5 and $10" in maths
    check "an escaped $ sign" in maths

  test "images: variants, a figure, a decorative image and the hero":
    let pictures = page("posts/a-walk-in-pictures/index.html")
    check "<picture>" in pictures
    check "type=\"image/avif\"" in pictures
    check "type=\"image/webp\"" in pictures
    check "<figcaption>The hill at the start of the walk.</figcaption>" in pictures
    check "<figcaption>The route, drawn as a vector image.</figcaption>" in pictures
    check "alt=\"\"" in pictures
    # The hero, from front matter, inside the theme's hero figure.
    let hero = pictures.find("<figure class=\"post-hero\">")
    check hero >= 0
    check "alt=\"A green hill under a blue sky with a yellow sun and a path up the hill\"" in
      pictures[max(hero, 0) .. pictures.find("</figure>", max(hero, 0))]
    let images = htmlElements(output / "posts/a-walk-in-pictures/index.html", "img")
    check images.allIt(it.hasKey("alt") and it.hasKey("width") and it.hasKey("height"))

  test "OpenGraph images: generated cards, a shared hero and an og_image":
    let welcome = htmlElements(output / "posts/welcome/index.html", "meta")
    let card = welcome.filterIt(it.getOrDefault("property") == "og:image")
    check card.len == 1
    if card.len == 1:
      let file = output / card[0]["content"].replace("https://example.org/", "")
      check file.endsWith(".png") and fileExists(file)
    let pictures = htmlElements(output / "posts/a-walk-in-pictures/index.html", "meta")
    check pictures.anyIt(it.getOrDefault("property") == "og:image:alt")
    let moved = htmlElements(output / "posts/moved-post/index.html", "meta")
    check moved.anyIt(it.getOrDefault("property") == "og:image" and
      it.getOrDefault("content").startsWith("https://example.org/assets/share."))

  test "feeds, the sitemap, robots.txt and structured data":
    check "<rss" in page("feed.xml")
    check "<feed" in page("atom.xml")
    check "<feed" in page("tags/writing/atom.xml")
    check "https://example.org/posts/moved-post/</loc><lastmod>2026-05-08</lastmod>" in page("sitemap.xml")
    check "Sitemap: https://example.org/sitemap.xml" in page("robots.txt")
    check "\"BlogPosting\"" in page("posts/welcome/index.html")

  test "the deploy files: headers with the policy, redirects with redirect_from":
    let headers = page("_headers")
    check "Strict-Transport-Security: max-age=31536000" in headers
    check "default-src 'none'; script-src 'none'" in headers
    # [images] remote_origins reaches the policy's img-src.
    check "img-src 'self' data: https://images.example.net;" in headers
    let redirects = page("_redirects")
    check "/feed /feed.xml 301" in redirects
    check "/2026/old-address.html /posts/moved-post/ 301" in redirects

  test "zero JavaScript: no script but JSON-LD, no script files":
    var pages, jsonLd = 0
    for file in walkDirRec(output):
      check not file.endsWith(".js")
      if file.endsWith(".html"):
        for script in htmlElements(file, "script"):
          checkpoint file
          check script.getOrDefault("type") == "application/ld+json"
          inc jsonLd
        inc pages
    # Not vacuous: the pages were there and their JSON-LD was read.
    check pages >= 20
    check jsonLd >= pages

  test "taxonomy titles, a site layout with an include, data and a collection without pages":
    check "<h1>Writing" in page("tags/writing/index.html")
    check "<h1>Pictures and media" in page("categories/media/index.html")
    let reading = page("reading/index.html")
    check "<ul class=\"reading-list\"><li><a href=\"https://commonmark.org/\">CommonMark</a></li>" in reading
    check "<li>Weather notes: A second project, listed by the reading layout</li>" in reading
    check not dirExists(output / "projects")

  test "front matter: canonical, permalink, date, excerpt and noindex":
    let crossPosted = page("posts/2026/cross-posted/index.html")
    check "<link rel=\"canonical\" href=\"https://example.net/articles/cross-posted/\"" in crossPosted
    check "datetime=\"2026-05-22\"" in crossPosted
    check "An article that first appeared on another site." in page("posts/index.html")
    let colophon = page("colophon/index.html")
    check "<meta name=\"robots\" content=\"noindex\"" in colophon
    check "/colophon/" notin page("sitemap.xml")

  test "a preview build with --drafts and --future shows drafts and scheduled posts":
    checkpoint preview.output & preview.error
    check preview.exitCode == 0
    for draft in ["posts/next-steps/index.html", "posts/unfinished/index.html"]:
      let file = root / "preview" / draft
      check fileExists(file)
      if fileExists(file):
        check "<meta name=\"robots\" content=\"noindex\"" in readFile(file)
    check fileExists(root / "preview/posts/scheduled/index.html")
    check "unfinished" notin readFile(root / "preview/feed.xml")

  test "the site's og.svg.nim replaces the theme's card template":
    proc welcomeCard(site: string): string =
      for meta in htmlElements(site / "posts/welcome/index.html", "meta"):
        if meta.getOrDefault("property") == "og:image":
          return readFile(site / meta["content"].replace("https://example.org/", ""))
    let withTemplate = welcomeCard(output)
    let themeCard = exampleCopy()
    removeFile(themeCard / "og.svg.nim")
    let themed = inSite(themeCard, "build", "--now", clock)
    check themed.exitCode == 0
    let withoutTemplate = welcomeCard(themeCard / "public")
    removeDir(themeCard)
    check withTemplate.startsWith("\x89PNG") and withoutTemplate.startsWith("\x89PNG")
    check withTemplate != withoutTemplate

  test "isonim-blog check passes on the example":
    let checked = inSite(root, "check")
    checkpoint checked.output & checked.error
    check checked.exitCode == 0
    check checked.output.contains(" 0 errors")
    # Not vacuous: check built and read the site.
    let summary = checked.output.splitLines.filterIt(it.startsWith("Checked "))
    check summary.len == 1
    if summary.len == 1:
      check parseInt(summary[0].split(' ')[1]) >= 20

removeDir(root)
