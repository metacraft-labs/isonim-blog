## Pure model contracts on C and JS. Real shared front-matter APIs; no doubles.
import std/[unittest, strutils, sequtils]
import isonim_blog/[model, archives, syndication]

suite "site model":
  test "configuration retains unknown nested values and typed settings":
    let config = parseConfig(%*{"title": "Notebook", "url": "https://example.org/",
      "base_path": "/journal", "author": {"name": "Ada"},
      "extra_feature": {"a": [true, 7, "text"]},
      "collections": {"notes": {"output": true, "permalink": "/notes/:slug/"}}})
    check config.url == "https://example.org"
    check config.basePath == "/journal"
    check config.extra == %*{"extra_feature": {"a": [true, 7, "text"]}}
    check config.collections["notes"].output
    check config.scriptPolicy == spNone
    # Unknown keys nested in known tables stay in those tables for layouts.
    let nested = parseConfig(%*{"title": "N", "feeds": {"future_option": 1},
      "output": {"scripts": "islands", "preload": ["a"]},
      "collections": {"notes": {"permalink": "/n/:slug/", "sort_by": "title"}}})
    check nested.feeds["future_option"].getInt == 1
    check nested.output["preload"] == %*["a"]
    check nested.scriptPolicy == spDeclared
    check nested.collections["notes"].extra == %*{"sort_by": "title"}
    check not nested.collections["notes"].output
    check nested.extra.len == 0
    expect BlogError: discard parseConfig(%*{"title": "N", "output": {"scripts": "all"}})
    expect BlogError: discard parseConfig(%*{"title": "N", "collections": {"posts": {}}})
    expect BlogError: discard parseConfig(%*{"title": "N", "collections": {"bad name": {}}})
    expect BlogError: discard parseConfig(%*{"title": "N", "paginate": 0})
    expect BlogError: discard parseConfig(%*{"title": 7})
    expect BlogError: discard parseConfig(%*{"title": "N", "url": "https://example.org/path"})

  test "[markdown] math and diagrams are typed, off by default, and validated":
    let plain = parseConfig(%*{"title": "N"})
    check not plain.math
    check plain.diagrams.len == 0
    let on = parseConfig(%*{"title": "N", "markdown": {"math": true,
      "diagrams": ["dot", "d2", "dot"], "highlight_theme": "theme"}})
    check on.math
    check on.diagrams == @["dot", "d2"]
    # Keys this version does not type stay in the table for layouts.
    check on.markdown["highlight_theme"].getStr == "theme"
    for (markdown, message) in [
        (%*{"math": "yes"}, "math must be a boolean"),
        (%*{"diagrams": "d2"}, "markdown.diagrams must be a list of diagram languages"),
        (%*{"diagrams": ["mermaid"]}, "markdown.diagrams may name only d2 and dot, not mermaid"),
        (%*{"diagrams": [1]}, "markdown.diagrams may name only d2 and dot, not 1")]:
      var failure = ""
      try: discard parseConfig(%*{"title": "N", "markdown": markdown})
      except BlogError as cause: failure = cause.msg
      check failure.startsWith(message)
  test "dates validate calendars and metadata overrides names":
    let page = pageFromSource("posts/2020-01-02-old.md",
      "---\ndate: 2024-02-29\nslug: new\ntitle: A title\ncustom: [a, b]\n---\nBody", "posts", "/:year/:month/:day/:slug/")
    check page.date == "2024-02-29"
    check page.url == "/2024/02/29/new/"
    check page.extra.getList("custom") == @["a", "b"]
    check page.body == "Body"
    check page.bodyLine == 7
    for bad in ["2023-02-29", "2024-13-01", "2024-00-01", "2024-01-32", "0x24-01-01"]:
      expect BlogError: discard validDate(bad)
    expect BlogError: discard pageFromSource("posts/undated.md", "Body", "posts", "/:slug/")
    check pageFromSource("drafts/undated.md", "Body", "posts", "/:slug/", true).noindex

  test "every permalink placeholder and clean file mapping":
    var page = Page(source: "post.md", date: "2024-02-03", slug: "hello", title: "Hello World",
      categories: @["Nim", "Web UI"], collection: "notes")
    check permalinkFor("/:year/:month/:day/:slug/:title/:categories/:collection/:name/", page) ==
      "/2024/02/03/hello/hello-world/nim/web-ui/notes/hello/"
    check outputPath("/") == "index.html"
    check outputPath("/about") == "about/index.html"
    check outputPath("/404.html") == "404.html"
    for bad in ["relative", "//host/a", "/../a", "/a//b", "/a?x", "/%2e%2e/a", "/a\\b", "/a#x"]:
      expect BlogError: discard cleanRoute(bad)
    expect BlogError: discard permalinkFor("/:unknown/", page)

  test "collisions name both sources and cover case and index aliases":
    for route in ["/same/", "/same", "/SAME/index.html"]:
      try:
        checkCollisions([Page(source: "first.md", url: "/same/", output: true),
          Page(source: "second.md", url: route, output: true)])
        check false
      except BlogError as cause:
        check cause.msg.contains("first.md")
        check cause.msg.contains("second.md")

  test "redirect_from entries are literal site paths under the base path":
    check redirectSource("", "/2019/old-post.html") == "/2019/old-post.html"
    check redirectSource("", "/old/moved/") == "/old/moved/"
    check redirectSource("/journal", "/old") == "/journal/old"
    for bad in ["", "old", "//host/x", "/a b", "/a?b", "/a#b", "/a/*", "/:slug/", "/%20",
        "/a/../b", "/./a", "/a//b", "/a\\b", "/!x"]:
      expect BlogError: discard redirectSource("", bad)

  test "ordering is date descending then slug ascending":
    var pages = @[Page(slug: "b", date: "2020-01-01"), Page(slug: "z", date: "2021-01-01"), Page(slug: "a", date: "2020-01-01")]
    pages.sortPages()
    check pages[0].slug == "z"
    check pages[1].slug == "a"
    check pages[2].slug == "b"

  test "feed, taxonomy and archive settings keep unknown keys and refuse ambiguous patterns":
    let defaults = parseConfig(%*{"title": "N"})
    check defaults.rssPath == "/feed.xml"
    check defaults.atomPath == "/atom.xml"
    check defaults.perTagFeeds and defaults.fullContentFeeds
    check defaults.tagPermalink == "/tags/:name/"
    check defaults.categoryPermalink == "/categories/:name/"
    # The default index is the home page; it yields to a content page there
    # (`loadSite` moves it to /posts/). An explicit index never yields.
    check defaults.indexPermalink == "/"
    check defaults.indexYields
    check defaults.yearPermalink == "/:year/"
    check defaults.monthPermalink == ""
    let custom = parseConfig(%*{"title": "N",
      "feeds": {"rss": "", "atom": "/a/atom.xml", "per_tag": false, "later": 1},
      "archives": {"month": "/:year/:month/", "index": "/", "later": true},
      "taxonomies": {"tags": {"permalink": "/t/:slug/"}, "categories": {"permalink": ""}}})
    check custom.rssPath == "" and custom.atomPath == "/a/atom.xml" and not custom.perTagFeeds
    check custom.feeds["later"].getInt == 1
    check custom.archives["later"].getBool
    check custom.monthPermalink == "/:year/:month/"
    check custom.indexPermalink == "/"
    check not custom.indexYields
    check custom.tagPermalink == "/t/:slug/" and custom.categoryPermalink == ""
    check custom.extra.len == 0
    for bad in [%*{"feeds": {"rss": "feed.xml"}}, %*{"feeds": {"atom": "/a/"}},
        %*{"feeds": {"rss": "/a/../b.xml"}}, %*{"feeds": {"full_content": "no"}},
        %*{"archives": {"year": "/y/"}}, %*{"archives": {"month": "/:month/"}},
        %*{"archives": {"index": "/:year/"}}, %*{"archives": {"year": "/:year/:day/"}},
        %*{"taxonomies": {"tags": {"permalink": "/tags/"}}},
        %*{"taxonomies": {"tags": {"permalink": "/:name/:name/"}}}]:
      var node = bad
      node["title"] = %"N"
      expect BlogError: discard parseConfig(node)

proc pureSite(): Site =
  ## A site assembled from real front matter, without the native loader.
  result.config = parseConfig(%*{"title": "Notes", "url": "https://example.org",
    "base_path": "/journal", "paginate": 2, "author": {"name": "Ada", "url": "/about/"}})
  var pages: seq[Page]
  for (source, raw) in [
      ("posts/2020-01-01-a.md", "---\ntitle: A\ntags: [x]\nseries: S\nseries_order: 2\n---\nA"),
      ("posts/2020-01-01-b.md", "---\ntitle: B\ntags: [x, y]\nseries: S\nseries_order: 1\n---\nB"),
      ("posts/2021-03-04-c.md", "---\ntitle: C\ncategories: [k]\nseries: S\n---\nSee [a](/journal/posts/a/)."),
      ("posts/2022-05-06-d.md", "---\ntitle: D\ntags: [y]\n---\nD")]:
    var page = pageFromSource(source, raw, "posts", "/posts/:slug/")
    page.url = cleanRoute(result.config.basePath & page.url)
    page.content = "<p>" & page.title & " <a href=\"/journal/posts/a/\">a</a></p>"
    pages.add page
  var draft = pageFromSource("drafts/e.md", "---\ntitle: E\ntags: [x]\n---\nE", "posts", "/posts/:slug/", true)
  draft.url = cleanRoute(result.config.basePath & draft.url)
  pages.add draft
  var future = pageFromSource("posts/2099-01-01-f.md", "---\ntitle: F\ntags: [x]\n---\nF", "posts", "/posts/:slug/")
  future.future = true
  future.url = cleanRoute(result.config.basePath & future.url)
  pages.add future
  pages.sortPages()
  result.pages = pages
  result.posts = pages
  result.buildDate = "2023-01-01"
  linkNavigation(result)

suite "navigation, listings and feeds":
  test "previous/next, series order, term indexes and generated pages":
    let site = pureSite()
    check site.posts.mapIt(it.slug) == @["f", "d", "c", "a", "b", "e"]
    let b = site.posts[4]
    check b.next.url == "/journal/posts/a/" and b.previous.url == "/journal/posts/e/"
    check site.posts[0].next.url == "" and site.posts[^1].previous.url == ""
    # Explicit series_order first, then date and slug.
    check b.seriesPosts.mapIt(it.title) == @["B", "A", "C"]
    check site.pages[4].seriesPosts == b.seriesPosts
    check toSeq(site.tags.keys) == @["x", "y"]
    check site.tags["x"].mapIt(it.slug) == @["f", "a", "b", "e"]
    let generated = generatedPages(site)
    # This site has no home page, so the default index takes it (`loadSite`
    # moves it to /posts/ when a content page is the home page).
    check generated.mapIt(it.url) == @["/journal/", "/journal/page/2/",
      "/journal/page/3/", "/journal/tags/x/", "/journal/tags/y/",
      "/journal/categories/k/", "/journal/2099/", "/journal/2022/", "/journal/2021/",
      "/journal/2020/"]
    check generated.mapIt(it.layout) == @["index", "index", "index", "tag", "tag",
      "category", "archive", "archive", "archive", "archive"]
    check generated[1].listing.mapIt(it.slug) == @["c", "a"]
    check generated[1].previousPageUrl == "/journal/" and generated[1].nextPageUrl == "/journal/page/3/"
    check generated[2].pageNumber == 3 and generated[2].pageCount == 3
    check generated[9].listing.mapIt(it.slug) == @["a", "b"]
    check generated[9].kind == pkYear and generated[9].term == "2020"
    check generated[4].updated == "2022-05-06"
    # A listing's updated date and sitemap presence ignore previews: tag x
    # also lists the future post f and the draft e, and the 2099 archive
    # lists only f, so it exists only in a --future preview.
    check generated[3].updated == "2020-01-01"
    check generated[6].term == "2099" and generated[6].listsOnlyPreviews
    check generated[6].updated == ""
    check not generated[2].listsOnlyPreviews and not generated[3].listsOnlyPreviews
    check generated.filterIt(it.listsOnlyPreviews).len == 1
    # An undated draft is listed by the index and its tags, never by a year.
    check generated.filterIt(it.kind == pkYear).mapIt(it.term) == @["2099", "2022", "2021", "2020"]
    check generated[2].listing.mapIt(it.slug) == @["b", "e"]
    check tagFeedUrl(site, "x") == "/journal/tags/x/atom.xml"

  test "feeds skip drafts and future posts; JSON-LD types; absolute URLs":
    let site = pureSite()
    check feedPosts(site).mapIt(it.slug) == @["d", "c", "a", "b"]
    let files = siteFeeds(site)
    check files.mapIt(it.path) == @["/journal/feed.xml", "/journal/atom.xml",
      "/journal/tags/x/atom.xml", "/journal/tags/y/atom.xml"]
    check files[0].content.count("<item>") == 4
    check "<title>E</title>" notin files[0].content and "<title>F</title>" notin files[0].content
    check files[2].content.count("<entry>") == 2
    check files[1].content.contains("href=&quot;https://example.org/journal/posts/a/&quot;")
    # The author url "/about/" is a site path, so it sits under base_path.
    check files[1].content.contains("<uri>https://example.org/journal/about/</uri>")
    check "<title>Notes — x</title>" in files[2].content
    # A tag feed takes its title from data/tags.toml when the tag has one.
    var titled = site
    titled.data = %*{"tags": {"x": {"title": "Ex"}}}
    check "<title>Notes — Ex</title>" in siteFeeds(titled)[2].content
    # An absolute author url is kept as written.
    var elsewhere = site
    elsewhere.config.author = %*{"name": "Ada", "url": "https://other.example/ada"}
    check "<uri>https://other.example/ada</uri>" in siteFeeds(elsewhere)[1].content
    check jsonLdFor(site, site.posts[1], "https://example.org/journal/posts/d/").contains("\"@type\":\"BlogPosting\"")
    # A post's image is its OpenGraph image, as given; its front-matter
    # `image` (a path relative to its source) is never resolved on its own.
    var hero = site.posts[1]
    hero.image = "photo.png"
    check "\"image\"" notin jsonLdFor(site, hero, "https://example.org/journal/posts/d/")
    check jsonLdFor(site, hero, "https://example.org/journal/posts/d/",
      "https://example.org/journal/assets/posts/d/photo.0123456789.png").contains(
      "\"image\":\"https://example.org/journal/assets/posts/d/photo.0123456789.png\"")
    let home = Page(url: "/journal/", title: "Home")
    check jsonLdFor(site, home, "https://example.org/journal/").contains("\"@type\":\"WebSite\"")
    check jsonLdFor(site, Page(url: "/journal/x/"), "u").contains("\"@type\":\"WebPage\"")
    var empty = site
    empty.posts = @[]
    empty.tags.clear()
    check siteFeeds(empty)[1].content.contains("<updated>2023-01-01T00:00:00Z</updated>")
    var noOrigin = site
    noOrigin.config.url = ""
    expect BlogError: discard siteFeeds(noOrigin)

suite "site origin":
  test "reserved example origins are placeholders; other origins are not":
    for url in ["https://example.org", "https://example.com", "http://example.net:8080",
        "https://www.example.org", "https://blog.example", "https://EXAMPLE.ORG"]:
      checkpoint url
      check isPlaceholderOrigin(url)
    for url in ["https://notes.test", "https://example.org.uk", "https://myexample.org",
        "https://example.io", "http://localhost:4000", "", "https://examples.org"]:
      checkpoint url
      check not isPlaceholderOrigin(url)

suite "check settings":
  test "skip_external takes host names and http(s) URL prefixes, normalised and validated":
    let config = parseConfig(%*{"title": "N", "check": {"skip_external": [
      "Twitter.com", "HTTPS://LinkedIn.com/In/", "linkedin.com", "twitter.com",
      " https://www.example.org/Members "]}})
    # Host names and the scheme and host of prefixes lose their case; the
    # path of a prefix keeps it; duplicates collapse; surrounding space goes.
    check config.skipExternal == @["twitter.com", "https://linkedin.com/In/", "linkedin.com",
      "https://www.example.org/Members"]
    # [check] is a known table, not an unknown key for layouts.
    check config.extra.len == 0
    check parseConfig(%*{"title": "N"}).skipExternal.len == 0
    check parseSkipExternal("http://127.0.0.1:8080/skipped/") == "http://127.0.0.1:8080/skipped/"
    check parseSkipExternal("xn--bcher-kva.example") == "xn--bcher-kva.example"
    check parseSkipExternal("https://Example.COM") == "https://example.com"
    for bad in ["", "  ", "ftp://example.com/", "mailto:x@example.com", "example.com/path",
        "example.com:8080", "https://", "https://user@example.com/", "https://example.com/a b",
        "https://example.com/#top", "-bad.example", "bad-.example", ".example.com",
        "example.com.", "exa mple.com", "*.example.com", "example..com", "//example.com/"]:
      checkpoint bad
      expect BlogError: discard parseSkipExternal(bad)
    for node in [%*{"skip_external": "twitter.com"}, %*{"skip_external": [1]},
        %*{"skip_external": ["ok.example", "bad/path"]}, %*{"skip_extrenal": ["twitter.com"]},
        %*{"skip_external": [], "other": true}]:
      checkpoint $node
      expect BlogError: discard parseConfig(%*{"title": "N", "check": node})
    expect BlogError: discard parseConfig(%*{"title": "N", "check": ["twitter.com"]})

  test "skip_external matches prefixes, and hosts with their subdomains":
    let skip = parseConfig(%*{"title": "N", "check": {"skip_external": [
      "twitter.com", "https://example.org/members/"]}}).skipExternal
    for url in ["https://twitter.com/someone", "http://twitter.com", "https://mobile.twitter.com/x",
        "https://TWITTER.com/x", "https://twitter.com./x", "https://example.org/members/page",
        "HTTPS://Example.ORG/members/", "https://example.org/members/?q=1"]:
      checkpoint url
      check skipsExternal(skip, url)
    for url in ["https://nottwitter.com/x", "https://twitter.com.evil.example/x",
        "https://example.org/Members/page", "https://example.org/membership", "http://example.org/members/x",
        "https://example.org/", "https://www.example.org/members/x"]:
      checkpoint url
      check not skipsExternal(skip, url)
    check not skipsExternal(@[], "https://twitter.com/")

  test "excerpt anchor prefixes are unique per page and never a heading anchor":
    check excerptAnchorPrefix("/posts/hello/") == "excerpt.posts.hello_"
    check excerptAnchorPrefix("/") == "excerpt._"
    check excerptAnchorPrefix("/2019/old_post.html") == "excerpt.2019.old~5Fpost~2Ehtml_"
    check excerptAnchorPrefix("/Notes/é/") == "excerpt.Notes.~C3~A9_"
    # Paths a naive encoding would merge stay apart: `/` and `-`, `/` and
    # `.`, and an underscore that would end the prefix early.
    let urls = ["/a-b/", "/a/b/", "/a.b/", "/a_b/", "/a/b_/", "/a~2Eb/"]
    var prefixes: seq[string]
    for url in urls:
      let prefix = excerptAnchorPrefix(url)
      check prefix notin prefixes
      check prefix.count('_') == 1 and prefix.endsWith("_")
      prefixes.add prefix
    # Heading slugs are [a-z0-9-]; the `.` keeps a prefix from being one.
    check '.' in excerptAnchorPrefix("/")

  test "an excerpt's own links stay in-page; feeds get the parser's IDs back":
    let prefix = excerptAnchorPrefix("/posts/hello/")
    let rendered = "<p>A note<sup id=\"" & prefix & "fnref-1\"><a href=\"/posts/hello/#" & prefix &
      "fn-1\">1</a></sup> and <a href=\"/posts/hello/#setup\">setup</a>.</p><li id=\"" & prefix &
      "fn-1\"><a href=\"/posts/hello/#" & prefix & "fnref-1\">↩</a></li>"
    let page = inPageExcerptLinks(rendered, prefix)
    check page == "<p>A note<sup id=\"" & prefix & "fnref-1\"><a href=\"#" & prefix &
      "fn-1\">1</a></sup> and <a href=\"/posts/hello/#setup\">setup</a>.</p><li id=\"" & prefix &
      "fn-1\"><a href=\"#" & prefix & "fnref-1\">↩</a></li>"
    # Text that merely mentions the prefix is not a link.
    check inPageExcerptLinks("<p>#" & prefix & "fn-1</p>", prefix) == "<p>#" & prefix & "fn-1</p>"
    check withoutExcerptAnchors(page, prefix) == "<p>A note<sup id=\"fnref-1\"><a href=\"#fn-1\">1</a>" &
      "</sup> and <a href=\"/posts/hello/#setup\">setup</a>.</p><li id=\"fn-1\"><a href=\"#fnref-1\">↩</a></li>"

suite "analytics settings":
  proc failure(table: JsonNode): string =
    ## The message a site.toml with `[output] analytics = table` fails with.
    try:
      discard parseConfig(%*{"title": "N", "output": {"analytics": table}})
      ""
    except BlogError as cause: cause.msg

  test "built-in providers write the vendor's snippet and its documented origins":
    let cloudflare = parseConfig(%*{"title": "N", "output": {"analytics":
      {"provider": "cloudflare", "token": "0123456789abcdef0123456789abcdef"}}}).analyticsSetup
    check cloudflare.provider == "cloudflare"
    check cloudflare.scripts == @[externalScript("https://static.cloudflareinsights.com/beacon.min.js?" &
      "token=0123456789abcdef0123456789abcdef", role = srAnalytics)]
    check cloudflare.scriptOrigins == @["https://static.cloudflareinsights.com"]
    check cloudflare.connectOrigins == @["https://cloudflareinsights.com"]
    check cloudflare.imageOrigins.len == 0
    let plausible = parseAnalytics(%*{"provider": "plausible", "src": "https://plausible.io/js/pa-Ab_c-12.js"})
    check plausible.scripts.len == 2
    check plausible.scripts[0] == externalScript("https://plausible.io/js/pa-Ab_c-12.js", role = srAnalytics)
    check plausible.scripts[1].body.endsWith("plausible.init()")
    check plausible.scripts[1].role == srAnalytics
    check plausible.scriptOrigins == @["https://plausible.io"]
    check plausible.connectOrigins == @["https://plausible.io"]
    check plausible.imageOrigins.len == 0
    let google = parseAnalytics(%*{"provider": "google", "id": "g-abc123"})
    check google.scripts[0] == externalScript("https://www.googletagmanager.com/gtag/js?id=G-ABC123",
      role = srAnalytics)
    check google.scripts[1] == inlineScript("window.dataLayer=window.dataLayer||[];" &
      "function gtag(){dataLayer.push(arguments);}gtag('js',new Date());gtag('config','G-ABC123');",
      role = srAnalytics, slot = ssHeadEnd)
    check google.scriptOrigins == @["https://www.googletagmanager.com"]
    check google.connectOrigins == @["https://www.googletagmanager.com", "https://*.google-analytics.com",
      "https://*.google.com"]
    check google.imageOrigins == @["https://www.googletagmanager.com", "https://*.google-analytics.com"]
    # A built-in script is allowed by its vendor origin, never by its URL.
    check google.scriptSource("https://www.googletagmanager.com/gtag/js?id=G-ABC123") ==
      "https://www.googletagmanager.com"
    check google.scriptSource("https://stats.example/x.js") == ""
    # custom, beacon and none are unchanged, and add no vendor origins.
    let beacon = parseAnalytics(%*{"provider": "beacon", "src": "/beacon.js"})
    check beacon.scripts == @[externalScript("/beacon.js", role = srAnalytics)]
    check beacon.scriptOrigins.len == 0 and beacon.connectOrigins.len == 0
    check parseAnalytics(%*{"provider": "custom", "snippet": "x()"}).scripts ==
      @[inlineScript("x()", role = srAnalytics, slot = ssHeadEnd)]
    check parseAnalytics(newJObject()).provider == "none"
    check parseAnalytics(newJObject()).scripts.len == 0

  test "a built-in provider refuses a missing or malformed value":
    check failure(%*{"provider": "cloudflare"}).startsWith("cloudflare analytics requires token")
    check "token must be the site token" in failure(%*{"provider": "cloudflare", "token": "abc\"x"})
    check "token must be the site token" in failure(%*{"provider": "cloudflare", "token": "a&b=c"})
    check failure(%*{"provider": "plausible"}).startsWith("plausible analytics requires src")
    for src in ["https://plausible.io/js/script.js", "https://evil.example/js/pa-x.js",
        "http://plausible.io/js/pa-x.js", "https://plausible.io/js/pa-.js", "https://plausible.io/js/pa-x.js?a",
        "https://plausible.io/js/pa-x\".js"]:
      check "must be the site's Plausible script" in failure(%*{"provider": "plausible", "src": src})
    check failure(%*{"provider": "google"}).startsWith("google analytics requires id")
    for id in ["UA-1234-1", "G-", "G-AB');alert(1);('", "GTM-ABC"]:
      check "must be a Google Analytics 4 measurement ID" in failure(%*{"provider": "google", "id": id})
    check failure(%*{"provider": "matomo"}).startsWith("unknown analytics provider matomo")
    check "custom analytics requires snippet" in failure(%*{"provider": "custom"})
    check "beacon analytics requires src" in failure(%*{"provider": "beacon"})
    check "output.analytics.token must be a string" in failure(%*{"provider": "cloudflare", "token": 7})

  test "a beacon src is a root-relative path or an https URL":
    # A src is copied into script-src. Whitespace, ';', ',' or quotes would
    # add a source or another directive ('unsafe-inline', a second
    # script-src). http, javascript and data are not https URLs with a host;
    # a backslash after the first '/' is read as '/', so '/\host' is not on
    # the site; a fullwidth semicolon is not a host character.
    for src in ["https://x/a.js; script-src 'unsafe-inline'", "https://stats.example/a.js evil",
        "https://stats.example/a.js\n", "'unsafe-inline'", "http://stats.example/beacon.js",
        "javascript:alert(1)", "https://a.example/a.js,https://b.example/b.js",
        "//cdn.example/beacon.js", "beacon.js", "https://", "https:///no-host.js",
        "/\\cdn.example/beacon.js", "https://user@stats.example/beacon.js", "data:text/javascript,1",
        "https://stats.example/a.js\tx", "https://stats\xEF\xBC\x9Bexample/a.js"]:
      checkpoint src
      let message = failure(%*{"provider": "beacon", "src": src})
      check message.startsWith("output.analytics.src must be a root-relative path")
      check src in message
    let beacon = parseAnalytics(%*{"provider": "beacon", "src": "/assets/beacon.js"})
    check beacon.scripts == @[externalScript("/assets/beacon.js", role = srAnalytics)]
    check parseAnalytics(%*{"provider": "beacon", "src": "https://stats.example/beacon.js"}).scripts ==
      @[externalScript("https://stats.example/beacon.js", role = srAnalytics)]

  test "connect_origins are validated and normalised as remote image origins, after the vendor's":
    let setup = parseAnalytics(%*{"provider": "cloudflare", "token": "abc",
      "connect_origins": ["HTTPS://Collect.Example:443/", "https://cloudflareinsights.com",
        "http://127.0.0.1:8080", "https://collect.example"]})
    check setup.connectOrigins == @["https://cloudflareinsights.com", "https://collect.example",
      "http://127.0.0.1:8080"]
    check parseAnalytics(%*{"provider": "custom", "snippet": "x()",
      "connect_origins": ["https://a.example"]}).connectOrigins == @["https://a.example"]
    for bad in ["https://collect.example/path", "ftp://collect.example", "collect.example",
        "https://user@collect.example", "//collect.example"]:
      check failure(%*{"provider": "beacon", "src": "/b.js", "connect_origins": [bad]}).startsWith(
        "output.analytics.connect_origins: not an http or https origin")
    check "connect_origins must be a list" in failure(%*{"provider": "beacon", "src": "/b.js",
      "connect_origins": "https://a.example"})
    check "connect_origins must be a list" in failure(%*{"provider": "beacon", "src": "/b.js",
      "connect_origins": [7]})
    check "connect_origins needs a provider" in failure(%*{"connect_origins": ["https://a.example"]})
    check "connect_origins needs a provider" in failure(%*{"provider": "none",
      "connect_origins": ["https://a.example"]})

  test "site.toml og_image is a typed setting, not an extra":
    let config = parseConfig(%*{"title": "N", "og_image": " /cover.png ", "other": 1})
    check config.ogImage == "/cover.png"
    check config.extra == %*{"other": 1}
    check parseConfig(%*{"title": "N"}).ogImage == ""
    expect BlogError: discard parseConfig(%*{"title": "N", "og_image": 7})

suite "site.toml defaults and validation":
  test "language, timezone, permalinks and pagination take the documented defaults":
    let config = parseConfig(%*{"title": "N"})
    check config.language == "en"
    check config.timezone == "UTC"
    check config.permalink == "/posts/:slug/"
    check config.paginate == 10
    # A collection without a permalink is served under its own name.
    check parseConfig(%*{"title": "N", "collections": {"notes": {}}}).collections["notes"].permalink ==
      "/notes/:slug/"
    # Known top-level keys are typed settings, not extras for layouts.
    let set = parseConfig(%*{"title": "N", "paginate": 3, "language": "fr", "timezone": "Europe/Sofia"})
    check set.paginate == 3 and set.language == "fr" and set.timezone == "Europe/Sofia"
    check set.extra.len == 0

  test "url is an http(s) origin and base_path a clean site path":
    check parseConfig(%*{"title": "N", "url": "http://localhost:4000/"}).url == "http://localhost:4000"
    for bad in ["ftp://example.org", "https://example.org/?x=1", "https://example.org/#top",
        "https://", "example.org"]:
      checkpoint bad
      expect BlogError: discard parseConfig(%*{"title": "N", "url": bad})
    check parseConfig(%*{"title": "N", "base_path": "/journal/"}).basePath == "/journal"
    for bad in ["journal", "/a b", "/a/../b", "//journal", "/a%20b"]:
      checkpoint bad
      expect BlogError: discard parseConfig(%*{"title": "N", "base_path": bad})

  test "[images] takes the documented defaults and validates every setting":
    let defaults = parseConfig(%*{"title": "N"})
    check defaults.imageWidths == @[480, 960, 1600]
    check defaults.imageFormats == @["avif", "webp"]
    check defaults.maxImageBytes == 2_000_000
    check defaults.imageQuality == (avif: 50, webp: 75)
    check defaults.remoteImageOrigins.len == 0
    let custom = parseConfig(%*{"title": "N", "images": {"widths": [320, 640],
      "formats": ["webp", "webp"], "max_source_bytes": 5, "quality": {"avif": 40},
      "remote_origins": ["https://cdn.example.net", "HTTPS://CDN.example.net:443/"]}})
    check custom.imageWidths == @[320, 640]
    check custom.imageFormats == @["webp"]
    check custom.maxImageBytes == 5
    # Each format's quality is set on its own; the other keeps its default.
    check custom.imageQuality == (avif: 40, webp: 75)
    check parseConfig(%*{"title": "N", "images": {"quality": {"webp": 90}}}).imageQuality ==
      (avif: 50, webp: 90)
    check parseConfig(%*{"title": "N", "images": {"quality": {"avif": 1, "webp": 100}}}).imageQuality ==
      (avif: 1, webp: 100)
    # Origins are normalised, then listed once.
    check custom.remoteImageOrigins == @["https://cdn.example.net"]
    for bad in [%*{"widths": [0]}, %*{"widths": [-480]}, %*{"widths": "480"}, %*{"widths": [1.5]},
        %*{"formats": ["png"]}, %*{"formats": "webp"}, %*{"max_source_bytes": 0},
        %*{"quality": {"avif": 0}}, %*{"quality": {"webp": 101}}, %*{"quality": {"jpeg": 50}},
        %*{"quality": 50}, %*{"remote_origins": ["https://cdn.example.net/path"]},
        %*{"remote_origins": "https://cdn.example.net"}]:
      checkpoint $bad
      expect BlogError: discard parseConfig(%*{"title": "N", "images": bad})

  test "a feed path refuses percent escapes":
    expect BlogError: discard parseConfig(%*{"title": "N", "feeds": {"rss": "/feed%20x.xml"}})
    expect BlogError: discard parseConfig(%*{"title": "N", "feeds": {"atom": "/a%2Fb.xml"}})

  test "skip_external host labels are at most 63 characters":
    let label = "a".repeat(63)
    check parseSkipExternal(label & ".example") == label & ".example"
    expect BlogError: discard parseSkipExternal(label & "a.example")

  test "placeholder origins include the bare .example name and a trailing dot":
    for url in ["http://example/", "https://example.org./", "https://www.EXAMPLE.com.:8080/x"]:
      checkpoint url
      check isPlaceholderOrigin(url)

suite "routes, permalinks and front matter":
  test "permalinks refuse colons and percent escapes":
    for bad in ["/a:b/", "/caf%C3%A9/", "/a%2Fb/", "/%41/"]:
      checkpoint bad
      expect BlogError: discard cleanRoute(bad)
    check cleanRoute("/caf-e/") == "/caf-e/"

  test "a redirect_from entry refuses DEL":
    expect BlogError: discard redirectSource("", "/old\x7fpost/")

  test "output routes are relative to the base path":
    check outputRoute("", "/posts/x/") == "/posts/x/"
    check outputRoute("/journal", "/journal") == "/"
    check outputRoute("/journal", "/journal/") == "/"
    check outputRoute("/journal", "/journal/posts/x/") == "/posts/x/"
    for outside in ["/journalism/x/", "/other/", "/"]:
      checkpoint outside
      expect BlogError: discard outputRoute("/journal", outside)

  test "a generated page's pattern names an unsupported placeholder":
    check expandPattern("/:year/:month/", [("year", "2020"), ("month", "02")]) == "/2020/02/"
    var failure = ""
    try: discard expandPattern("/:year/:nope/", [("year", "2020")])
    except BlogError as cause: failure = cause.msg
    check failure == "unsupported placeholder :nope in /:year/:nope/"

  test "dates have a nonzero year; updated is validated and defaults to the date":
    expect BlogError: discard validDate("0000-01-01")
    check validDate("0001-01-01") == "0001-01-01"
    let page = pageFromSource("posts/2020-01-02-a.md", "A", "posts", "/:slug/")
    check page.updated == "2020-01-02"
    check pageFromSource("posts/2020-01-02-a.md", "---\nupdated: 2021-03-04\n---\nA", "posts",
      "/:slug/").updated == "2021-03-04"
    for bad in ["2024-13-01", "2023-02-29", "yesterday"]:
      checkpoint bad
      expect BlogError: discard pageFromSource("posts/2020-01-02-a.md",
        "---\nupdated: " & bad & "\n---\nA", "posts", "/:slug/")

  test "slugs collapse runs of other characters and must not be empty":
    check slugify("Hello -- World!") == "hello-world"
    check slugify("  C++ & Nim  ") == "c-nim"
    check slugify("Web UI") == "web-ui"
    for bad in ["!!!", "", "  "]:
      checkpoint bad
      expect BlogError: discard slugify(bad)
    var page = Page(source: "x.md", title: "Hello -- World", date: "2024-02-03")
    check permalinkFor("/:title/", page) == "/hello-world/"

  test "a date placeholder needs a date":
    let undated = Page(source: "drafts/x.md", slug: "x")
    for pattern in ["/:year/:slug/", "/:month/:slug/", "/:day/:slug/"]:
      checkpoint pattern
      var failure = ""
      try: discard permalinkFor(pattern, undated)
      except BlogError as cause: failure = cause.msg
      check failure == "drafts/x.md: permalink requires a date"

  test "a post bundle takes its date and slug from its directory":
    let page = pageFromSource("posts/2020-01-02-hello/index.md", "---\ntitle: Hello\n---\nBody",
      "posts", "/posts/:slug/")
    check page.slug == "hello"
    check page.date == "2020-01-02"
    check page.url == "/posts/hello/"

  test "front matter draft, slug, title, layout and image_alt":
    # `draft: true` under posts/ is a draft, kept out of the index, and needs no date.
    let draft = pageFromSource("posts/idea.md", "---\ndraft: true\n---\nA", "posts", "/posts/:slug/")
    check draft.draft and draft.noindex
    check not pageFromSource("posts/2020-01-01-a.md", "A", "posts", "/posts/:slug/").draft
    for slug in ["a/b", "a b", "a:b", "a?b", "a#b", "a\\\\b"]:
      checkpoint slug
      expect BlogError: discard pageFromSource("pages/x.md", "---\nslug: \"" & slug & "\"\n---\nX",
        "pages", "/:slug/")
    # Without a title, the name is the title with its dashes as spaces.
    let about = pageFromSource("pages/about-us.md", "Body", "pages", "/:slug/")
    check about.title == "about us"
    check about.slug == "about-us"
    # The default layout is `post` for posts and `page` otherwise.
    check about.layout == "page"
    check pageFromSource("posts/2020-01-01-a.md", "A", "posts", "/:slug/").layout == "post"
    check pageFromSource("notes/a.md", "A", "notes", "/notes/:slug/").layout == "page"
    expect BlogError: discard pageFromSource("pages/x.md", "---\nimage: a.png\n---\nX", "pages", "/:slug/")
    let decorative = pageFromSource("pages/x.md", "---\nimage: a.png\nimage_alt: \"\"\n---\nX",
      "pages", "/:slug/")
    check decorative.image == "a.png" and decorative.imageAlt == ""

  test "redirect_from is a typed setting, not an extra":
    let page = pageFromSource("pages/x.md", "---\nredirect_from: [/old/]\nmood: calm\n---\nX",
      "pages", "/:slug/")
    check page.redirectFrom == @["/old/"]
    check "redirect_from" notin page.extra
    check page.extra.getStr("mood") == "calm"

  test "pages with the same date and slug are ordered by source":
    var pages = @[Page(slug: "a", date: "2020-01-01", source: "posts/b.md"),
      Page(slug: "a", date: "2020-01-01", source: "notes/a.md")]
    pages.sortPages()
    check pages.mapIt(it.source) == @["notes/a.md", "posts/b.md"]

  test "collisions skip pages without output and cover a file beneath a page's file":
    checkCollisions([Page(source: "a.md", url: "/same/", output: true),
      Page(source: "b.md", url: "/same/", output: false)])
    var failure = ""
    try:
      checkCollisions([Page(source: "file.md", url: "/notes.html", output: true),
        Page(source: "dir.md", url: "/notes.html/a/", output: true)])
    except BlogError as cause: failure = cause.msg
    check "file.md" in failure and "dir.md" in failure

proc postsSite(config: JsonNode; sources: openArray[(string, string)]): Site =
  ## A site of posts from real front matter, in site order, with its
  ## navigation and term indexes linked.
  result.config = parseConfig(config)
  for (source, raw) in sources:
    result.posts.add pageFromSource(source, raw, "posts", result.config.permalink)
  result.posts.sortPages()
  result.pages = result.posts
  linkNavigation(result)

suite "archives":
  test "turned-off tag and category pages have no URL, no feed and no listing":
    let site = postsSite(%*{"title": "N", "taxonomies": {"tags": {"permalink": ""},
      "categories": {"permalink": ""}}},
      [("posts/2020-01-01-a.md", "---\ntags: [x]\ncategories: [k]\n---\nA")])
    check tagUrl(site, "x") == ""
    check categoryUrl(site, "k") == ""
    check tagFeedUrl(site, "x") == ""
    # The indexes still hold the terms for layouts.
    check site.tags.len == 1 and site.categories.len == 1
    let generated = generatedPages(site)
    check generated.filterIt(it.kind in {pkTag, pkCategory}).len == 0
    check generated.mapIt(it.url) == @["/", "/2020/"]

  test "a tag's Atom feed needs per-tag feeds, Atom and a directory tag page":
    let posts = [("posts/2020-01-01-a.md", "---\ntags: [x]\n---\nA")]
    check tagFeedUrl(postsSite(%*{"title": "N"}, posts), "x") == "/tags/x/atom.xml"
    check tagFeedUrl(postsSite(%*{"title": "N", "feeds": {"per_tag": false}}, posts), "x") == ""
    check tagFeedUrl(postsSite(%*{"title": "N", "feeds": {"atom": ""}}, posts), "x") == ""
    let filePages = postsSite(%*{"title": "N", "taxonomies": {"tags": {"permalink": "/tags/:name.html"}}}, posts)
    check tagUrl(filePages, "x") == "/tags/x.html"
    check tagFeedUrl(filePages, "x") == ""

  test "a term title from data must be a string":
    var site = postsSite(%*{"title": "N"}, [("posts/2020-01-01-a.md", "---\ntags: [x, y]\n---\nA")])
    site.data = %*{"tags": {"x": {"title": 7}, "y": {"title": "Why"}}}
    check termTitle(site, "tags", "x") == "x"
    check termTitle(site, "tags", "y") == "Why"
    check termTitle(site, "categories", "y") == "y"

  test "posts without series_order read by date, then slug":
    let site = postsSite(%*{"title": "N"}, [
      ("posts/2020-01-03-a.md", "---\nseries: S\n---\nA"),
      ("posts/2020-01-01-z.md", "---\nseries: S\n---\nZ"),
      ("posts/2020-01-02-m.md", "---\nseries: S\n---\nM"),
      ("posts/2020-01-02-b.md", "---\nseries: S\n---\nB"),
      ("posts/2020-01-04-solo.md", "Solo")])
    check site.posts[0].seriesPosts.len == 0
    check site.posts[1].seriesPosts.mapIt(it.url) == @["/posts/z/", "/posts/b/", "/posts/m/", "/posts/a/"]

  test "the records in site.pages carry the posts' navigation":
    let site = postsSite(%*{"title": "N"}, [("posts/2020-01-01-a.md", "A"),
      ("posts/2020-01-02-b.md", "B"), ("posts/2020-01-03-c.md", "C")])
    check site.pages.mapIt(it.slug) == @["c", "b", "a"]
    check site.pages[1].next.url == "/posts/c/"
    check site.pages[1].previous.url == "/posts/a/"
    check site.pages[0].next.url == "" and site.pages[2].previous.url == ""

  test "a listing's updated date is the newest updated, or date, of its posts":
    let site = postsSite(%*{"title": "N"}, [
      ("posts/2020-01-01-a.md", "---\nupdated: 2021-06-01\n---\nA"),
      ("posts/2020-05-01-b.md", "B")])
    let generated = generatedPages(site)
    check generated.filterIt(it.kind == pkYear).mapIt(it.updated) == @["2021-06-01"]
    check generated[0].updated == "2021-06-01"

  test "a site without posts still has one empty index page":
    let generated = generatedPages(postsSite(%*{"title": "N"}, []))
    check generated.len == 1
    let index = generated[0]
    check index.kind == pkIndex and index.url == "/"
    check index.listing.len == 0
    check index.pageNumber == 1 and index.pageCount == 1
    check index.previousPageUrl == "" and index.nextPageUrl == ""
    # It lists no preview, so it stays in the sitemap.
    check not index.listsOnlyPreviews

  test "index pages are titled and linked by number":
    let site = postsSite(%*{"title": "Notes", "paginate": 1}, [("posts/2020-01-01-a.md", "A"),
      ("posts/2020-01-02-b.md", "B")])
    let index = generatedPages(site).filterIt(it.kind == pkIndex)
    check index.mapIt(it.title) == @["Posts", "Posts, page 2"]
    check index.mapIt(it.description) == @["Every post of Notes", "Every post of Notes, page 2"]
    check index.mapIt(it.nextPageUrl) == @["/page/2/", ""]
    check index.mapIt(it.previousPageUrl) == @["", "/"]

  test "an index that names a .html file keeps its later pages out from under that file":
    # A permalink ending in .html is written as that file, so page 2 of the
    # index /blog.html cannot live beneath it (/blog.html/page/2/): the
    # build refused that as an output collision between index pages 1 and 2.
    let posts = [("posts/2020-01-01-a.md", "A"),
      ("posts/2020-01-02-b.md", "B"), ("posts/2020-01-03-c.md", "C")]
    let site = postsSite(%*{"title": "N", "paginate": 1,
      "archives": {"index": "/blog.html"}}, posts)
    let generated = generatedPages(site)
    let index = generated.filterIt(it.kind == pkIndex)
    check index.mapIt(it.url) ==
      @["/blog.html", "/blog/page/2/", "/blog/page/3/"]
    check index.mapIt(outputPath(it.url)) ==
      @["blog.html", "blog/page/2/index.html", "blog/page/3/index.html"]
    check index.mapIt(it.nextPageUrl) ==
      @["/blog/page/2/", "/blog/page/3/", ""]
    check index.mapIt(it.previousPageUrl) ==
      @["", "/blog.html", "/blog/page/2/"]
    # The collision check every build runs (`loadSite`) accepts the pages.
    checkCollisions(site.pages & generated)
    # Later pages go beneath the name without .html; an index.html pages as
    # its directory does, and a name that cannot be a directory pages beside
    # its file.
    for (value, basePath, second) in [
        ("/notes/all.html", "", "/notes/all/page/2/"),
        ("/blog.html", "/journal", "/journal/blog/page/2/"),
        ("/notes/index.html", "", "/notes/page/2/"),
        ("/index.html", "", "/page/2/"), ("/.html", "", "/page/2/"),
        ("/a/..html", "", "/a/page/2/")]:
      checkpoint value & " under base_path '" & basePath & "'"
      let paged = postsSite(%*{"title": "N", "paginate": 2,
        "base_path": basePath, "archives": {"index": value}}, posts)
      let pages = generatedPages(paged)
      check pages.filterIt(it.kind == pkIndex).mapIt(it.url)[1] == second
      checkCollisions(paged.pages & pages)

  test "month archives, when configured, list each month's posts":
    let site = postsSite(%*{"title": "N", "archives": {"month": "/:year/:month/"}}, [
      ("posts/2020-02-01-a.md", "A"), ("posts/2020-02-20-b.md", "B"),
      ("posts/2020-03-01-c.md", "C"), ("posts/2021-02-01-d.md", "D")])
    let months = generatedPages(site).filterIt(it.kind == pkMonth)
    check months.mapIt(it.term) == @["2021-02", "2020-03", "2020-02"]
    check months.mapIt(it.url) == @["/2021/02/", "/2020/03/", "/2020/02/"]
    check months.mapIt(it.layout) == @["archive", "archive", "archive"]
    check months[2].listing.mapIt(it.slug) == @["b", "a"]
    check months[2].title == "2020-02" and months[2].description == "Posts from 2020-02"
    check months[2].source == "generated month archive 2020-02"
    check generatedPages(site).filterIt(it.kind == pkYear).mapIt(it.source) ==
      @["generated year archive 2021", "generated year archive 2020"]
