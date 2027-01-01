---
title: Configuration
kind: reference
persona: site-operator
verifies:
  commands:
    - isonim-blog build
    - isonim-blog check
  tests:
    - tests/test_model_pure.nim
    - tests/test_site_model.nim
    - tests/test_example_blog.nim
  files:
    - examples/blog/site.toml
---

# Configuration

This page lists every setting a site reads: the keys of `site.toml`, the
front-matter keys of a post, page or collection entry, and the permalink
placeholders. [`examples/blog/site.toml`](../../examples/blog/site.toml)
sets most of them.

## `site.toml`

`site.toml` sits at the root of the site. It is parsed with Python's
standard `tomllib`, so the whole TOML 1.0 language is accepted.

```toml
title = "Field Notes"                 # required
description = "A small technical notebook"
url = "https://notes.example.net"     # canonical origin; required to build
base_path = ""                        # for a site served under a sub-path
language = "en"
timezone = "UTC"                      # an IANA zone; decides the build date
permalink = "/posts/:slug/"           # default for posts
theme = "isonim-blog-theme-minimal"   # a theme package, or a directory relative to the site
paginate = 10                         # posts per index page
author = { name = "Example Author", url = "/about/" }
og_image = ""                         # the image listing pages share

[collections.notes]
output = true
permalink = "/notes/:slug/"

[taxonomies]                          # "" as a permalink turns a listing off
tags = { permalink = "/tags/:name/" }
categories = { permalink = "/categories/:name/" }

[archives]
year = "/:year/"
month = ""                            # off by default; e.g. "/:year/:month/"

[feeds]                               # "" as a path turns a feed off
rss = "/feed.xml"
atom = "/atom.xml"
per_tag = true                        # an Atom feed per tag page
full_content = true                   # false: the excerpt only

[markdown]
math = false                          # true: $...$, $$...$$ and math fences become MathML
diagrams = []                         # ["d2", "dot"]: these fences become inline SVG

[images]
widths = [480, 960, 1600]             # variant widths, in pixels
formats = ["avif", "webp"]            # variant formats: "avif" and/or "webp"
max_source_bytes = 2_000_000          # a larger image is an error
quality = { avif = 50, webp = 75 }    # variant encoder quality, 1 to 100
remote_origins = []                   # origins pages may show images from

[check]
skip_external = []                    # links `check --external` does not request

[output]
scripts = "none"                      # "none" or "islands"
analytics = { provider = "none" }
```

### Top-level keys

| Key           | Default           | Meaning                                                                                                                                                                                                                                                                                            |
| ------------- | ----------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `title`       | none: required    | The site's title                                                                                                                                                                                                                                                                                   |
| `description` | `""`              | The site's description; the fallback meta description (see [Descriptions](#descriptions))                                                                                                                                                                                                          |
| `url`         | `""`              | The canonical origin, `http://` or `https://` with a host and no path. `build` fails without it unless `--url` gives one, and so does `check`; when it is unset, `serve` builds for its own origin. See [Feeds, sitemap and structured data](building-a-site.md#feeds-sitemap-and-structured-data) |
| `base_path`   | `""`              | The sub-path the site is served under, such as `"/blog"`; a trailing `/` is dropped. See [Serving under a sub-path](building-a-site.md#serving-under-a-sub-path)                                                                                                                                   |
| `language`    | `"en"`            | The `lang` of every page                                                                                                                                                                                                                                                                           |
| `timezone`    | `"UTC"`           | An IANA time zone; a post is future when its date is after the build date in this zone                                                                                                                                                                                                             |
| `permalink`   | `"/posts/:slug/"` | The URL pattern of posts (see [Permalinks](#permalinks))                                                                                                                                                                                                                                           |
| `theme`       | `""`              | A theme package name or a directory relative to the site (see [Themes](themes.md#naming-a-theme-in-sitetoml))                                                                                                                                                                                      |
| `paginate`    | `10`              | Posts per post-index page; a positive integer                                                                                                                                                                                                                                                      |
| `author`      | `{}`              | `name`, `url` and `email` of the site's author, used in feeds and JSON-LD. Feeds name the site's `title` when `name` is unset. A root-relative `url` is a path of the site                                                                                                                         |
| `og_image`    | `""`              | The OpenGraph image of listing pages: a URL, or a file relative to the site root (see [Images and OpenGraph images](building-a-site.md#images-and-opengraph-images))                                                                                                                               |

A theme reads settings of its own from `site.toml` too, such as the minimal
theme's `wrap_code` (see [Themes](themes.md#long-code-lines-and-wide-tables)).
Any top-level key not listed here is kept in `site.extra`, where layouts can
read it.

### `[collections.<name>]`

Each table declares a collection whose entries are the Markdown files in
`collections/<name>/`. The name `posts` is reserved for posts.

| Key         | Default            | Meaning                                                                                                 |
| ----------- | ------------------ | ------------------------------------------------------------------------------------------------------- |
| `output`    | `false`            | `true` writes a page for each entry; with `false` the entries reach layouts only, in `site.collections` |
| `permalink` | `"/<name>/:slug/"` | The URL pattern of the entries                                                                          |

Other keys of the table are kept in the collection's `extra`.

### `[taxonomies]`, `[archives]` and `[feeds]`

| Key                       | Default                                | Meaning                                                                                                                                                                                                             |
| ------------------------- | -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `taxonomies.tags`         | `{ permalink = "/tags/:name/" }`       | The URL of each tag page; exactly one `:name` (or `:slug`) placeholder; `""` turns tag pages off                                                                                                                    |
| `taxonomies.categories`   | `{ permalink = "/categories/:name/" }` | The same for category pages                                                                                                                                                                                         |
| `archives.index`          | unset                                  | The paginated post index. Unset, it is the home page, and moves to `/posts/` when a content page takes the home page; `""` turns it off (see [Archives and pagination](building-a-site.md#archives-and-pagination)) |
| `archives.year`           | `"/:year/"`                            | Year archives; `""` turns them off                                                                                                                                                                                  |
| `archives.month`          | `""`                                   | Month archives, such as `"/:year/:month/"`; off by default                                                                                                                                                          |
| `feeds.rss`, `feeds.atom` | `"/feed.xml"`, `"/atom.xml"`           | The paths of the RSS 2.0 and Atom feeds; `""` turns a feed off                                                                                                                                                      |
| `feeds.per_tag`           | `true`                                 | An Atom feed next to each tag page                                                                                                                                                                                  |
| `feeds.full_content`      | `true`                                 | `false` puts only each post's excerpt in the feeds                                                                                                                                                                  |

Unknown keys in these tables stay in them (`site.config.taxonomies`,
`site.config.archives`, `site.config.feeds`), where layouts can read them.

### `[markdown]`

| Key        | Default | Meaning                                                                                               |
| ---------- | ------- | ----------------------------------------------------------------------------------------------------- |
| `math`     | `false` | `true` renders `$…$`, `$$…$$` and `math` fences to MathML (see [Maths](markdown.md#maths))            |
| `diagrams` | `[]`    | The fence languages rendered to inline SVG: `"d2"` and `"dot"` (see [Diagrams](markdown.md#diagrams)) |

### `[images]`

| Key                | Default                    | Meaning                                                                   |
| ------------------ | -------------------------- | ------------------------------------------------------------------------- |
| `widths`           | `[480, 960, 1600]`         | The widths, in pixels, of the responsive variants                         |
| `formats`          | `["avif", "webp"]`         | The variant formats: `"avif"` and `"webp"`                                |
| `max_source_bytes` | `2_000_000`                | A larger image file is an error                                           |
| `quality`          | `{ avif = 50, webp = 75 }` | Encoder quality, from 1 to 100; any key but `avif` and `webp` is an error |
| `remote_origins`   | `[]`                       | The origins (`scheme://host[:port]`) pages may show images from           |

See [Images and OpenGraph images](building-a-site.md#images-and-opengraph-images).

### `[check]`

`skip_external` lists the links `isonim-blog check --external` does not
request: host names, which cover their subdomains, and `http://` or
`https://` URL prefixes. Any other key in `[check]` is an error. See
[`check`](writing-and-previewing.md#check).

### `[output]`

| Key         | Default                 | Meaning                                                                                                                                          |
| ----------- | ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `scripts`   | `"none"`                | `"none"`: no scripts; `"islands"`: the islands layouts declare (see [Zero JavaScript by default](building-a-site.md#zero-javascript-by-default)) |
| `analytics` | `{ provider = "none" }` | One analytics script on every page (see [Analytics](building-a-site.md#analytics))                                                               |

Unknown keys in `[output]` stay in `site.config.output`.

### TOML values in layouts

Layouts receive `site.toml` values as JSON. TOML values with no JSON
equivalent arrive as tagged objects: `{"$toml": "datetime" | "date" | "time",
"value": "<ISO 8601>"}`, `{"$toml": "integer", "value": "<digits>"}` for
integers beyond 2^53, and `{"$toml": "float", "value": "nan" | "inf" |
"-inf"}`. A table that itself has a `$toml` key is wrapped as
`{"$toml": "table", "value": {...}}`. Data files in `data/` arrive the same
way, in `site.data`.

## Front matter

Front matter is a YAML subset between `---` lines at the top of a Markdown
file.

| Key                      | Default                                                                                               | Meaning                                                                                                                                                |
| ------------------------ | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `title`                  | the file name, with dashes as spaces                                                                  | The page's title                                                                                                                                       |
| `description`            | `""`                                                                                                  | The meta description (see [Descriptions](#descriptions))                                                                                               |
| `date`                   | the date in a post's file name                                                                        | `YYYY-MM-DD`. A post without a date is an error, unless it is a draft                                                                                  |
| `updated`                | `date`                                                                                                | `YYYY-MM-DD`; the sitemap `lastmod`, the Atom `updated` and the JSON-LD `dateModified`                                                                 |
| `slug`                   | the file name without its date                                                                        | The `:slug` of the permalink; `/`, `\`, `:`, `?`, `#` and spaces are refused                                                                           |
| `permalink`              | a post: the site's `permalink`; a collection entry: the collection's; a page: its path under `pages/` | The page's own URL pattern (see [Permalinks](#permalinks))                                                                                             |
| `layout`                 | `post` for posts, `page` otherwise                                                                    | The layout that renders the page                                                                                                                       |
| `tags`, `categories`     | `[]`                                                                                                  | Lists. When `data/tags.toml` exists, every tag must be declared there; its `title` names the tag's page, as `data/categories.toml` does for categories |
| `draft`                  | `false`                                                                                               | `true` keeps the file out of builds without `--drafts`, wherever it is, and marks its page `noindex`                                                   |
| `image`, `image_alt`     | none                                                                                                  | The hero image, a URL or a file relative to the page or the site root. `image_alt` is required with it; `image_alt: ""` marks a decorative image       |
| `og_image`               | none                                                                                                  | The page's OpenGraph image (see [Images and OpenGraph images](building-a-site.md#images-and-opengraph-images))                                         |
| `series`, `series_order` | none                                                                                                  | Posts sharing `series` are linked in `series_order`, then by date and slug                                                                             |
| `excerpt`                | the text before `<!--more-->`, or the first paragraph                                                 | The page's excerpt (see [Excerpts](markdown.md#excerpts))                                                                                              |
| `toc`                    | `false`                                                                                               | `true` puts a list of links to the page's headings before its content                                                                                  |
| `noindex`                | `false`                                                                                               | `true` adds `<meta name="robots" content="noindex">` and leaves the page out of the sitemap                                                            |
| `canonical`              | the page's own URL                                                                                    | The page's canonical URL                                                                                                                               |
| `redirect_from`          | `[]`                                                                                                  | Old site paths that redirect to the page with a 301 (see [`isonim-blog build`](building-a-site.md#isonim-blog-build))                                  |
| any other key            |                                                                                                       | Kept unchanged in `page.extra`, for layouts                                                                                                            |

### Descriptions

A page's `description` is its `<meta name="description">`, its OpenGraph and
Twitter description and its JSON-LD `description`. A page without one gets
its excerpt there instead (the text before `<!--more-->`, otherwise the first
paragraph, or the `excerpt` front matter key), with the markup removed and
cut at a word boundary to at most 160 characters; a page with no excerpt
either gets the site's `description`. This is the fallback of jekyll-seo-tag
and Hugo. The build warns about each page that uses a fallback, naming it,
and about a description longer than 160 characters (search results show
about that much, measured in pixels rather than characters, so this is a
guide, not a limit). Layouts still see the page's own `description`, empty
when it has none.

## Permalinks

Placeholders: `:year`, `:month`, `:day`, `:slug`, `:title`, `:categories`,
`:collection` and `:name`. A permalink ending in `/` is written as
`index.html` inside that directory (`/posts/hello/` becomes
`posts/hello/index.html`); one ending in `.html` is written as that file.
Two sources that resolve to the same output file, compared without regard to
case, are an error naming both files, and so is a page whose output file
would sit where another page's directory is.
