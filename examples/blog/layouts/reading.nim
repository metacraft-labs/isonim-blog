## The reading list: the page's own content, then the entries of
## data/reading.toml as a list of links. The theme's base layout frames it.
import std/json
import isonim_blog/model
import isonim/dsl/ui
import isonim/ssr/escape
const parent = "base"

proc layout*(page: Page; site: Site; content: string): string =
  var entries: seq[(string, string)]
  if not site.data.isNil and site.data.hasKey("reading"):
    for item in site.data["reading"]["items"]:
      entries.add((item["title"].getStr, item["url"].getStr))
  ui:
    article(class = "page"):
      h1: text page.title
      tdiv(class = "prose"):
        # Shared Markdown output is generated content, not authored structure.
        raw content
        ul(class = "reading-list"):
          for (title, url) in entries:
            li:
              a(href = url): text title
