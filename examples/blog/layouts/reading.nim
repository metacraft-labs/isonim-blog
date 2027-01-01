## The reading list: the page's own content, the entries of
## data/reading.toml, and the projects collection, whose entries have no
## pages of their own. The theme's base layout frames it.
import std/json
import isonim_blog/model
import isonim/dsl/ui
import isonim/ssr/escape
import ../includes/links
const parent = "base"

proc layout*(page: Page; site: Site; content: string): string =
  var reading: seq[(string, string)]
  if not site.data.isNil and site.data.hasKey("reading"):
    for item in site.data["reading"]["items"]:
      reading.add((item["title"].getStr, item["url"].getStr))
  var projects: seq[string]
  for entry in site.collections.getOrDefault("projects"):
    projects.add entry.title & ": " & entry.description
  let readingList = linkList("reading-list", reading)
  ui:
    article(class = "page"):
      h1: text page.title
      tdiv(class = "prose"):
        # Shared Markdown output is generated content, not authored structure.
        raw content
        raw readingList
        h2: text "Projects"
        ul(class = "project-list"):
          for project in projects:
            li: text project
