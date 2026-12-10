## A list of links, used by the reading layout.
import isonim/dsl/ui
import isonim/ssr/escape

proc linkList*(class: string; entries: seq[(string, string)]): string =
  ## `entries` are (title, url) pairs, in order.
  ui:
    ul(class = class):
      for (title, url) in entries:
        li:
          a(href = url): text title
