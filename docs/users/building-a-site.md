---
title: Building a site
kind: reference
persona: site-operator
verifies:
  commands:
    - isonim-blog build
  tests:
    - tests/test_site_model.nim
    - tests/test_cli_build.nim
    - tests/test_taxonomies.nim
    - tests/test_feeds.nim
    - tests/test_base_path.nim
    - tests/test_static_images.nim
    - tests/test_static_ogimage.nim
    - tests/test_zero_js_default.nim
    - tests/test_example_blog.nim
  files:
    - examples/blog/site.toml
    - nix/site.nix
---

# Building a site

`isonim-blog build` turns a directory of Markdown, data and IsoNim layouts into
a static site in `public/`. This page describes what it reads, how it maps
files to URLs, how layouts work, and how to build the same site reproducibly
with Nix. The example site [`examples/blog/`](../../examples/blog) uses the
features this page describes, except a `base_path`, islands and analytics.

## Directory layout

```
my-blog/
├── site.toml             # site configuration
├── posts/                # YYYY-MM-DD-slug.md, or YYYY-MM-DD-slug/index.md with files beside it
├── drafts/               # slug.md, no date; built only with --drafts
├── pages/                # about.md -> /about/, index.md -> /
├── collections/<name>/   # a collection declared in site.toml
├── layouts/              # layout modules (*.nim)
├── includes/             # partial modules (*.nim) that layouts import
├── data/                 # *.toml and *.json, available as site.data
├── assets/               # fingerprinted files referenced by content and layouts
├── static/               # copied verbatim to the output root (_headers, favicon.ico, ...)
└── og.svg.nim            # optional: the OpenGraph image template
```

Only `site.toml`, `og.svg.nim` and these directories are read. Anything else in the
repository (a README, documentation, design archives, tests) is never read or
published, so nothing needs excluding. Symbolic links inside the input
directories are refused rather than followed.

- A post's date comes from its file name; front matter may override it. A
  post without a date is an error.
- A post bundle is a dated directory with an `index.md`. Its other files are
  published as fingerprinted assets, and links to them from the post are
  rewritten.
- Drafts are built only with `--drafts`. Draft pages carry
  `<meta name="robots" content="noindex">`, and layouts can show a banner
  through `page.draft`.
- A post dated after "now" is left out unless `--future` is given. "Now" is
  the build clock: `--now` when it is given (an RFC 3339 date-time with an
  offset, such as `2026-11-01T00:00:00Z`, or seconds since the Unix epoch
  after an `@`, such as `@1793491200`), otherwise the current time. A bare
  number is refused: `--now 20261028` looks like a date but would mean a
  moment in 1970, so write `--now @20261028` if you mean seconds. The clock
  must lie between 1970-01-01T00:00:00Z and 9999-12-30T23:59:59Z. A post is future when
  its date is after the date of "now" in `site.toml`'s `timezone`. The build
  summary names the clock it used. The Nix build (below) uses the source's
  commit time instead, so its output does not depend on when it runs.
- A future-dated post is published by the first build after its date, so a
  scheduled post needs a scheduled build (see
  [Scheduled posts](#scheduled-posts)).
- `SOURCE_DATE_EPOCH` (https://reproducible-builds.org/specs/source-date-epoch/)
  dates only what the build writes: `sourceDateEpoch` in `build.json` and the
  date of a feed with no entries. It never decides which posts are published,
  so the 1980-01-01 that a Nix dev shell sets hides nothing. Without it, the
  build clock dates the output too.
- Drafts and future-dated posts included by `--drafts` or `--future` appear
  in listings, but never in feeds or the sitemap.

## Configuration

`site.toml` configures the site, and front matter configures each page; both
are listed in [Configuration](configuration.md), with the permalink
placeholders. The Markdown that posts and pages are written in — including
build-time syntax highlighting, tables, footnotes, maths (display formulas
in keyboard-reachable scroll boxes and long inline formulas wrapping at TeX
break points, with Safari and over-wide unbreakable pieces remaining known
limits) and diagrams — is described in [Markdown](markdown.md).

## Layouts and includes

A layout is a Nim module in `layouts/` exporting

```nim
proc layout*(page: Page; site: Site; content: string): string
```

written with IsoNim's `ui:` DSL. It may declare `const parent = "base"`, and
its output is then passed as `content` to the `base` layout, as in Jekyll.
Includes are ordinary modules in `includes/` that layouts import. Layouts
receive `site.posts`, `site.tags`, `site.categories` and `site.collections`
(every declared collection, by name) ordered by date (newest first), then
slug, and `site.data` with every data file.

A post also carries `page.previous` (the older post) and `page.next` (the
newer one), and, in a series, `page.seriesPosts` in reading order. The
`isonim_blog/listing` module renders these for a layout:
`postNavigationHtml(page)`, `seriesNavigationHtml(page)`,
`postListHtml(posts)` and `paginationHtml(page)`.

Content is data and layouts are code. `build` generates a small program from
the layouts and includes of the site and its theme, compiles it once, and runs
it over the content. The compiled program is reused while its sources are
unchanged: the cache key covers every layout and include, the IsoNim and
isonim-blog sources it is compiled against, the compiler version and the
compiler command, but no content. Editing Markdown therefore never recompiles.

A theme supplies `layouts/`, `includes/`, `assets/`, `og.svg.nim`, design
tokens and default configuration; see [Themes](themes.md). The site's file
wins over the theme's file of the same path, and `isonim-blog theme eject
<file>` copies a theme file into the site.

## Archives and pagination

Every build generates listing pages from the posts, each rendered through a
layout of its own name:

| Page                     | URL (default)                        | Layout     | `page.term`  |
| ------------------------ | ------------------------------------ | ---------- | ------------ |
| Post index, page 1       | `/` (or `/posts/`, see below)        | `index`    | empty        |
| Post index, page _n_ > 1 | `/page/<n>/` (or `/posts/page/<n>/`) | `index`    | empty        |
| One per tag              | `/tags/<tag>/`                       | `tag`      | the tag      |
| One per category         | `/categories/<category>/`            | `category` | the category |
| One per year             | `/<year>/`                           | `archive`  | `2020`       |
| One per month (opt-in)   | `/<year>/<month>/` when configured   | `archive`  | `2020-02`    |

`page.listing` holds the posts the page lists, newest first, then by slug;
`page.kind` says which kind of listing it is. Index pages also carry
`page.pageNumber`, `page.pageCount`, `page.previousPageUrl` (newer posts) and
`page.nextPageUrl` (older posts), `paginate` posts to a page. Term URLs use
the term's slug (`Web UI` becomes `web-ui`), and a tag's page title is the
`title` given for it in `data/tags.toml` when there is one (a category's, in
`data/categories.toml`). A site without one
of these layouts gets a plain built-in list. A generated page whose URL is also
claimed by a content page, or two terms with the same slug, are an error naming
both.

Where the post index lives: when `[archives] index` is not set, the paginated
post list is the home page (`/`, or the `base_path` when one is set), as in
Jekyll. A content page whose URL is the home page, normally `pages/index.md`,
takes the home page instead, and the post list moves to `/posts/` (page _n_ at
`/posts/page/<n>/`). An `index` set in `site.toml` never moves: a content page
at that URL is an error naming both. An `index` ending in `.html` is written as
that file, and page _n_ > 1 goes beneath its name without `.html`:
`/blog/page/<n>/` for `/blog.html`, and `/notes/page/<n>/` for
`/notes/index.html`, the same file as `/notes/`. `index = ""` turns the post
index off.

## Feeds, sitemap and structured data

- **Feeds.** `feed.xml` (RSS 2.0) and `atom.xml` (Atom) carry every published
  post with its full content, and each tag page has its own Atom feed next to
  it (`/tags/<tag>/atom.xml`), titled with the tag's `title` from
  `data/tags.toml` when it has one. Every URL in a feed is absolute, including the
  links and images inside post content. Every page links the feeds with
  `<link rel="alternate">`, and a tag page also links its own.
- **Sitemap.** `sitemap.xml` lists every page except drafts, `noindex` pages
  and future-dated posts, with `lastmod` from `updated` (or the date); a
  listing page's `lastmod` is the newest among its published posts. A listing
  that lists only drafts or future posts (in a `--drafts` or `--future`
  preview) is left out too. A site at the root of its host also gets a
  `robots.txt` that points to it, unless the site provides its own
  `static/robots.txt`; a site under a `base_path` gets none (see
  [Serving under a sub-path](#serving-under-a-sub-path)).
- **JSON-LD.** A post carries a schema.org `BlogPosting` with the site author
  as a `Person` (a root-relative author `url` is a path under `base_path`);
  the site root carries a `WebSite`; other pages carry a
  `WebPage` that is part of the `WebSite`.

All three need absolute URLs, so a build without `url` (in `site.toml` or
from `--url`) fails. `isonim-blog serve` is the exception: without a `url` it
builds for its own origin, `http://localhost:<port>`. A `url` on a domain
reserved for examples (`example.com`, `example.net`, `example.org` and their
subdomains, or any name under `.example`), such as the placeholder that
`new site` writes, builds with a warning naming it: canonical links, feeds and
the sitemap would point there. Replace it with the origin the site is deployed
at.

## Serving under a sub-path

Set `base_path` when the site is served below the root of its host, for
example at `https://example.net/blog/` (`base_path = "/blog"`; a trailing
slash is ignored). The model is the one Hugo (`baseURL` with a path), Jekyll
(`baseurl`), Eleventy (`pathPrefix`), Astro (`base`) and Zola use: **the
output directory is the base path's root.**

- Every URL the build writes carries the base path: links between pages,
  stylesheets, images and their responsive variants, the islands bundle,
  canonical links, OpenGraph and Twitter image URLs, JSON-LD, feed links and
  entries, sitemap locations, and the targets of `redirect_from` rules. A
  permalink (`/posts/:slug/`), a feed path (`/feed.xml`) and a `redirect_from`
  entry (`/old/`) are written without it; the build adds it. A root-relative
  `url` in `site.toml`, such as the author's `/about/`, is a path of the site
  too, so it becomes `/blog/about/`.
- No file is written under the base path. `/blog/posts/hello/` is
  `public/posts/hello/index.html`, `/blog/feed.xml` is `public/feed.xml`, and
  `static/favicon.ico` is `public/favicon.ico`, served at
  `/blog/favicon.ico`. Deploy `public/` so that the host serves it at
  `/blog/`: as a GitHub Pages project site, behind a reverse proxy that
  forwards `/blog/` to it, or copied into the `blog/` directory of the host's
  document root.
- No `robots.txt` is generated. Crawlers read `robots.txt` only at the root of
  a host ([RFC 9309 §2.3](https://www.rfc-editor.org/rfc/rfc9309#section-2.3)),
  and the output root of a site under a base path is not the host's root. Add
  the rules, and a `Sitemap:` line naming `https://example.net/blog/sitemap.xml`,
  to the `robots.txt` of whatever serves the host's root. A
  `static/robots.txt` is still copied, but crawlers ignore it at
  `/blog/robots.txt`.
- Host configuration files in the output (`_headers`, `_redirects`) are read
  by a host that serves `public/` as its own root, so their paths are paths
  from the output root: a `redirect_from` rule reads
  `/old/ /blog/posts/hello/ 301`, its source without the base path and its
  target, the address the visitor's browser follows, with it. Cloudflare
  Pages serves a project at the root of its own hostname, so a Pages site
  under a sub-path of another host needs a proxy in front of it that forwards
  `/blog/` with the prefix removed.
- `isonim-blog serve` serves `public/` at the base path
  (`http://127.0.0.1:4000/blog/`), so the preview resolves the same URLs as
  the deployed site; other paths answer 404. `isonim-blog check` follows the
  links the same way.

## Images and OpenGraph images

Every `<img>` on a built page, from Markdown or from a layout, is checked and
served responsively:

- It gets `width` and `height` from the image file itself (a JPEG's Exif
  orientation is taken into account), so the page does not shift while it
  loads. An `<img>` that already has both keeps them; one given dimension
  scales the other.
- A PNG, JPEG, WebP or AVIF (one still frame) becomes a `<picture>` with one
  `<source srcset>` per format in `[images] formats`, at each width in
  `[images] widths` below the image's own width, plus its own width when a
  configured width reaches it: an image is never enlarged. `sizes` says the
  image is at most its own width. The original stays the `<img src>`
  fallback. Variants are fingerprinted under `assets/`, with metadata
  removed.
- SVGs pass through unchanged (with their declared size when they have one),
  and so do GIFs and animated images, which resizing would freeze.
- The images of the page's main content, those inside its `<main>` element
  (every image, on a page without one), get `decoding="async"`. The first of
  them loads normally, because it is usually the largest thing on the screen
  when the page opens; every later one gets `loading="lazy"`. Images outside
  `<main>`, such as a logo in the header, keep the loading the layout gave
  them. A `loading` or `decoding` attribute the layout sets is kept.
- An image larger than `[images] max_source_bytes`, or a site path that names
  no file, is an error naming the page.
- Variants are encoded at `[images] quality`: `avif` and `webp`, each from 1
  to 100 (default AVIF 50, WebP 75). Lower values make smaller, softer
  files; changing a value re-encodes the variants it affects.

**Alt text.** Every image needs alt text that says what it shows, or an
explicit statement that it is decorative (it adds nothing a reader would
miss, like a divider or an ornament), so a screen reader skips it:

- In Markdown, `![A green hill under a blue sky](photo.png)` describes an
  image, and `![](rule.png){decorative}` marks one decorative; it is written
  with `alt=""`. A plain `![](photo.png)` is an error, because Markdown
  cannot tell a forgotten description from a decorative image. So is a
  decorative image with alt text. These errors name the file and the line.
- In a layout, `<img alt="">` (`img(src = ..., alt = "")`) is a decorative
  image, and an `<img>` with no `alt` attribute is an error, as is alt text of
  only spaces.
- A front-matter `image` needs `image_alt`; `image_alt: ""` marks it
  decorative.

**Images on other sites.** An image whose `src` is on another site must be on
an origin listed in `[images] remote_origins` (`scheme://host[:port]`, such
as `"https://cdn.example.net"`); any other is an error, and so is a
protocol-relative `//host/...` source. The listed origins are added to the
Content-Security-Policy's `img-src` (see [Zero JavaScript by default](#zero-javascript-by-default)),
so the browser shows what the build accepted. A remote image keeps its
markup. The build does not download it, so it cannot measure it: unless the
`<img>` has both `width` and `height` (a layout can set them; Markdown cannot),
the build warns that it has no dimensions, because the page will shift when
it loads. `data:` URLs are allowed. An absolute URL on the site's own origin
(the origin of `url`) needs no listing: the policy's `'self'` already allows
it. A root-relative path such as `/assets/photo.png` is still the better
form, because only a site file is measured and gets variants.

Every page also gets an OpenGraph image, referenced by `og:image` and
`twitter:image` with a `summary_large_image` Twitter card. It is the first of:

1. the page's `og_image`;
2. on a post or page, its hero `image`, when that is a JPEG, PNG or GIF;
3. on a post or page, a generated card (below);
4. on a listing page, the site's `og_image` from `site.toml`, else a site card.

Listing pages are the post index and its pages and the tag, category and
archive pages; they all share the one site card.

`og_image` (in front matter or `site.toml`) and `image` are a URL, or a file
of the site: in front matter named relative to the page's source (a file in
a post bundle) or to the site root, in `site.toml` relative to the site root.
A file that does not exist, or is not an image, fails the build naming the
page or `site.toml`. A hero image is shared as it is published (its
original file, not the AVIF and WebP variants, which not every social site
reads), so a large hero is shared large; a hero in another format (WebP,
AVIF, SVG) is not shared: the page gets its card, and the build warns. Set
`og_image` to a JPEG or PNG to share something else.

The head also describes the image: `og:image:width` and `og:image:height`
when its size is known (a file of the site, or a card, 1200x630; not an
image on another origin), and `og:image:alt` and `twitter:image:alt` from
the hero's `image_alt`, or the title a card shows (none for a decorative
hero, `image_alt: ""`, or an `og_image`). A post's JSON-LD `image` is the
same URL.

Cards are 1200x630 PNGs. Posts and pages each get their own. The site card
listing pages share is the
template's card for a listing page whose title is the site's `description`
(its `title` when there is none); a template can tell it apart by
`page.kind != pkContent`. The cards are rendered from an SVG template with [resvg](https://github.com/linebender/resvg)
and the bundled DejaVu fonts; the fonts installed on the machine are never
used. The built-in template shows the site title, the page title and the
post date. A site (or theme) replaces it with `og.svg.nim` at its root, a
module exporting

```nim
import isonim_blog/[model, og]
proc ogImage*(page: Page; site: Site): string =
  ## The SVG of the page's card; svgText escapes text, wrapLines breaks it.
  "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1200 630\">" &
    "<text x=\"80\" y=\"300\" font-size=\"64\">" & svgText(page.title) & "</text></svg>"
```

The SVG must be 1.91:1 and self-contained, so a template cannot read files.
A link (`href` under any namespace prefix, `src`, `xml:base`) must be a
`#fragment` or a `data:` URL, and CSS (in `<style>`, CDATA included, in a
`style` attribute or in any attribute's `url(...)`) may name only `#fragment`s;
anything else fails the build, as do `@import`, CSS escapes, a `<!DOCTYPE>`
(and with it any entity) and processing instructions such as
`<?xml-stylesheet?>`. A leading `<?xml ...?>` declaration is fine. Text uses the bundled DejaVu families; `serif`, `sans-serif` and
`monospace` mean DejaVu Sans.

The tools come from the Nix dev shell, the packaged CLI and `buildSite`, by
path: libvips (`ISONIM_BLOG_VIPS`), resvg (`ISONIM_BLOG_RESVG`) and the font
directory (`ISONIM_BLOG_OG_FONTS`). Both run with fixed settings, so the same
inputs give the same bytes; `isonim-blog build` keeps encoded variants under
`build/isonim-blog/images/` and reuses them.

## Zero JavaScript by default

With `scripts = "none"`, a built page contains no `<script>` element other
than `application/ld+json` and the configured analytics snippet. A layout
that emits any other script element, including an inert data block, fails the
build.

The generated `_headers` carries a Content-Security-Policy that starts from
`default-src 'none'` and allows only what the pages load:

```text
default-src 'none'; script-src 'none'; style-src 'self'; img-src 'self' data:;
font-src 'self'; media-src 'self'; manifest-src 'self'; base-uri 'self';
form-action 'self'; frame-ancestors 'none'
```

(on one line in the file). `script-src` is `'none'` without scripts; with
islands or analytics it is `'self'` for a script on the site, the URL of a
script elsewhere (a built-in analytics provider's script by its vendor's
origin) and the hash of an inline snippet, and `connect-src 'self'` is
added, followed by the analytics origins (see [Analytics](#analytics)).
`img-src` adds the origins in `[images] remote_origins`, and a built-in
provider's image origins. `frame-ancestors 'none'` keeps other sites from
framing the pages, and `form-action 'self'` keeps forms on the site.

There is no `'unsafe-inline'`. Stylesheets under `assets/` are allowed by
`'self'`. A `<style>` element a layout emits is allowed by the SHA-256 hash of
its text, which the build adds to `style-src` for the pages that carry it
(`style-src 'self' 'sha256-…'`), as Astro does for its inline styles. A
`style` attribute (in an inline SVG too) fails the build naming the page and
the element: a hash can allow one only with `'unsafe-hashes'`, so the browser
would otherwise ignore it. Move such rules into a stylesheet or a `<style>`
element. A `<style>` element inside an inline SVG must not contain `&` or
`<`, since its hash could not be computed from the text there. An island may
still set styles from its script through `element.style`, which the policy
does not restrict.

A `<link rel="stylesheet">` to another origin (an absolute or
protocol-relative URL other than the site's own) fails the build naming the
page and the element, since `style-src 'self'` would make the browser ignore
it; copy the stylesheet into `assets/`. A stylesheet that loads a font, image
or stylesheet from another origin (`@import`, `url()`) is blocked by the
browser too: `isonim-blog check` warns about every such target in the site's
own CSS, theme stylesheets and `<style>` elements included, and
`just test-theme` reports it for a theme in the browser.

When every page has the same policy, it is one rule for every path (`/*`),
which keeps even a large site far below Cloudflare Pages' limit of 100 header
rules. Layouts that emit different `<style>` elements on different pages
give each page its own rule, and the build warns above 100. Pages also
accepts no `_headers` line longer than 2,000 characters, and the policy is
one line, to which every origin and hash adds; the build warns about a longer
line, naming the path of its rule. A site's own
`static/_headers` is kept and the generated rules are appended to it. Some directives, `frame-ancestors` among them, work only in a header, so
a host other than Cloudflare Pages or Netlify needs the same policy set as a
response header.

With `scripts = "islands"`, a layout may declare interactive islands:

```nim
const islands* = [Island(module: "includes/counter", selector: "#counter")]
```

Each island module exports `proc mount*(element: Element)` on the JavaScript
backend, with `Element` from `isonim/web/dom_api`, and typically calls IsoNim's
`hydrate` there. All declared islands are compiled with `nim js` into one
fingerprinted bundle, loaded with `defer`.

## Analytics

`[output] analytics` adds one analytics script to every page, whatever
`scripts` says, and the Content-Security-Policy allows it:

```toml
[output.analytics]
provider = "cloudflare"
token = "0123456789abcdef0123456789abcdef"
```

| `provider`   | Settings                                                    | What the pages carry                                                                     | Policy                                                                                                                                                                                                                                              |
| ------------ | ----------------------------------------------------------- | ---------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `none`       |                                                             | nothing (the default)                                                                    |                                                                                                                                                                                                                                                     |
| `cloudflare` | `token`: the site token Cloudflare Web Analytics shows      | `https://static.cloudflareinsights.com/beacon.min.js?token=…`                            | `script-src https://static.cloudflareinsights.com`, `connect-src https://cloudflareinsights.com`                                                                                                                                                    |
| `plausible`  | `src`: the site's script, `https://plausible.io/js/pa-….js` | that script and Plausible's `plausible.init()` snippet                                   | `script-src https://plausible.io` and the snippet's hash, `connect-src https://plausible.io`                                                                                                                                                        |
| `google`     | `id`: a Google Analytics 4 measurement ID, `G-…`            | `https://www.googletagmanager.com/gtag/js?id=…` and Google's `gtag('config', …)` snippet | `script-src https://www.googletagmanager.com` and the snippet's hash; `connect-src https://www.googletagmanager.com https://*.google-analytics.com https://*.google.com`; `img-src https://www.googletagmanager.com https://*.google-analytics.com` |
| `beacon`     | `src`: `/beacon.js` or `https://host/script.js`             | that script                                                                              | `script-src` the URL or its origin (`'self'` on the site)                                                                                                                                                                                           |
| `custom`     | `snippet`: JavaScript                                       | that inline script                                                                       | `script-src` its hash                                                                                                                                                                                                                               |

The built-in origins are those each vendor documents for a Content Security
Policy: Cloudflare's
[Web Analytics FAQ](https://developers.cloudflare.com/web-analytics/faq/)
(for a manually added beacon, which this is), Plausible's
[troubleshooting guide](https://plausible.io/docs/troubleshoot-integration)
and Google's [tag CSP guide](https://developers.google.com/tag-platform/security/guides/csp)
("Google Analytics", without Ads features). A value is checked against the
format it is written into, so it cannot break out of the script or the
policy. A beacon `src` is a root-relative path or an `https` URL with a host,
and it cannot contain whitespace, `;`, `,`, quotes or control characters:
those would add another `script-src` source or another directive. An `https`
URL is allowed by that URL when it is a host-source, and by its origin when
it is not (a query string is not a path). A path on the site is covered by
`'self'`.

A script that sends its data to another origin needs that origin in
`connect-src`. List it in `connect_origins`, which every provider except
`none` takes:

```toml
[output.analytics]
provider = "beacon"
src = "https://stats.example.net/script.js"
connect_origins = ["https://collect.example.net"]
```

Each entry is an origin (`https://host[:port]`, no path), checked and
normalised as `[images] remote_origins` are, and follows the built-in
provider's origins in `connect-src`. Without it the browser blocks the
script's requests, and the analytics stay empty. A Google Analytics property
with Ads features linked needs further Google origins, which the guide above
lists per top-level domain.

Cloudflare can also inject its beacon at the edge for a site it proxies
("automatic setup"). That beacon reports to the site's own `/cdn-cgi/rum`,
and without a provider the policy blocks that script, while with the
`cloudflare` provider a page would carry two beacons. Use the `cloudflare`
provider (a manual setup) and leave automatic setup off.

## `isonim-blog build`

```sh
isonim-blog build [--drafts] [--future] [--now <time>] [--out public] [--url <origin>] [--incremental]
```

Run it in the site's directory. It prints whether the site program was
compiled or reused, then a summary, and exits with status 0 or 1. `--url`
replaces the canonical origin, for preview deployments. `--now` sets the
build clock that decides which posts are future; with it, rebuilding the same
files gives the same bytes. Compiled programs and
their caches live under `build/isonim-blog/`. The output directory is written
completely before it replaces the previous one, so a failed build leaves the
last good output in place. It may not overlap the input directories.
With `--incremental` (what `isonim-blog serve` uses) the complete output is
still produced first, but then only the files whose bytes changed are written
into the existing output directory and the files the build no longer produces
are removed; unchanged files keep their timestamps.

`redirect_from` entries in front matter become permanent (301) rules in the
generated `_redirects`, after the site's own `static/_redirects` if it has
one. Each entry is a literal site path (`/2019/old-post.html`, `/old/`); an
entry claimed by two pages, or equal to a page's own URL, fails the build.

Every build writes `build.json`: the generator, the source revision (a commit
when the builder knows one, otherwise a content hash of every file the build
could read), the isonim-blog and theme revisions, `sourceDateEpoch` and a
hash of the output, so a deployed site can be matched to its sources.

## Reproducible builds with Nix

The flake exports `lib.<system>.buildSite`:

```nix
isonim-blog.lib.${system}.buildSite {
  src = self;               # needs lastModified > 0; a flake input or self has it
  theme = null;             # a theme directory or flake input; default: theme in site.toml
  drafts = false;
  url = null;               # overrides url from site.toml
  now = null;               # the build clock; default: src.lastModified
}
```

It builds the site in the Nix sandbox, with no network and only `site.toml`
and the declared directories copied in. `src.lastModified` is both
`SOURCE_DATE_EPOCH` and, unless `now` is given, the build clock. For a flake's
`self` it is the time of the last commit (a dirty tree has its last commit's
time), so it names the source, not the moment the build ran. `now` takes what
`--now` takes, or an integer number of seconds. A `src` whose `lastModified` is
missing or 0 has no known time; rather than build the blog of 1970, with every
post left out, evaluation fails, unless `now` is given, as an integer, which
then also dates the output. Nothing in the output depends
on when or where it is built and every listing is sorted, so
`nix build --rebuild` reproduces it byte for byte. It
wraps IsoNim's `buildStaticSite`, which compiles the site program against the
pinned IsoNim.

## Scheduled posts

A post dated in the future is left out until a build runs whose clock is past
its date. Nothing publishes it by itself, as with Jekyll and Hugo: a scheduled
post needs a build, and a deployment, on or after its date.

- `isonim-blog build` uses the current time, so a scheduled job that runs it
  (once a day, say) and deploys the output publishes each post on its date.
- The Nix build uses the time of the last commit, so rebuilding the same
  commit never publishes anything new: that is what keeps it reproducible. A
  commit made on or after the date publishes the post. To publish on schedule
  without a commit, give the flake a second package with the current time as
  its clock and build it from the scheduled job with `--impure` (the current
  time is not available to a pure evaluation):

  ```nix
  packages.scheduled = isonim-blog.lib.${system}.buildSite {
    src = self;
    now = builtins.currentTime;  # nix build --impure .#scheduled
  };
  ```

  Its output depends on the day it is built, so compare such builds by their
  `build.json`, not by store path.
