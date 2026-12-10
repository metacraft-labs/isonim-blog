## The example site, `examples/blog/`, end to end: `isonim-blog build` and
## `isonim-blog check` through the real command dispatcher, the real Nim
## compiler, KaTeX, D2, Graphviz, libvips and resvg (the dev shell and the
## package build inject them), and the real filesystem. No test doubles.
##
## The example is the site the documentation points readers to, so every
## feature it is meant to show is asserted here in the built output: if a
## feature stops working, or the example stops using it, this suite fails.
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
    check "scheduled" notin page("feed.xml")

  test "the theme is the shipped minimal theme, found by its package name":
    let info = parseJson(page("build.json"))
    check info["components"][1]["name"].getStr == "theme"
    let home = page("index.html")
    check "class=\"skip-link\"" in home
    # data/navigation.json reaches the theme's header.
    check "href=\"/reading/\"" in home

  test "a home page from pages/index.md moves the paginated post list to /posts/":
    let list = page("posts/index.html")
    check "/posts/page/2/" in list
    check "A post that moved" in list
    check "Example Blog" in page("index.html")

  test "Markdown: tables with captions, tasks, footnotes, quotes, asides, a directive, a contents list":
    let tour = page("posts/a-tour-of-the-markdown/index.html")
    check "<caption id=\"table_caption-1\">How three features are written</caption>" in tour
    check "<input type=\"checkbox\" disabled checked>" in tour
    check "role=\"doc-endnotes\"" in tour
    check "<del>struck-through text</del>" in tour
    check "<blockquote>" in tour
    check "<aside>" in tour
    # The site's own :::pullquote directive renders its body as a quotation.
    check "A pull quote comes from this site" in tour
    check "<pre tabindex=\"0\"><code class=\"language-nim\">" in tour
    # toc: true puts a list of links to the headings before the content.
    check "<a href=\"#inline-text\">Inline text</a>" in tour
    check "id=\"inline-text\"" in tour
    # A link to another post's Markdown source becomes that post's URL.
    check "href=\"/posts/welcome/\"" in tour

  test "a series links its posts in reading order":
    let maths = page("posts/maths-and-diagrams/index.html")
    check "Getting started" in maths
    check "/posts/a-tour-of-the-markdown/" in maths
    check "/posts/a-walk-in-pictures/" in maths

  test "maths becomes MathML and diagrams inline SVG, with no script":
    let maths = page("posts/maths-and-diagrams/index.html")
    check maths.count("<math") >= 3
    check "class=\"math-scroll\"" in maths
    check maths.count("class=\"isonim-diagram\"") == 2
    check "$5 and $10" in maths

  test "images: variants, a figure, a decorative image and the hero":
    let pictures = page("posts/a-walk-in-pictures/index.html")
    check "<picture>" in pictures
    check "type=\"image/avif\"" in pictures
    check "type=\"image/webp\"" in pictures
    check "<figcaption>The hill at the start of the walk.</figcaption>" in pictures
    check "<figcaption>The route, drawn as a vector image.</figcaption>" in pictures
    check "alt=\"\"" in pictures
    check "A green hill under a blue sky with a yellow sun and a path up the hill" in pictures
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
    let moved = page("posts/moved-post/index.html")
    check "/assets/share." in moved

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

  test "isonim-blog check passes on the example":
    let checked = inSite(root, "check")
    checkpoint checked.output & checked.error
    check checked.exitCode == 0
    let report = checkSite(root)
    check report.errors == 0
    check report.pages >= 20
    check report.feeds >= 7

removeDir(root)
