## Blog output policy checks: complete script elements, including inert data,
## `<style>` elements, which the generated Content-Security-Policy allows by
## their hashes, style attributes, which it blocks, stylesheets linked from
## another origin, which it blocks too, and the `@import` and `url()` targets
## of the site's own CSS, which `check` reports when they are on another origin.
## The framework's executable-script scanner intentionally has a wider data
## exemption; blog pages allow only JSON-LD plus explicitly declared scripts.
import std/[htmlparser, xmltree, strutils, strtabs]
from std/unicode import Rune, `$`
from isonim/static/urls import webOrigin
export xmltree

proc scriptElements*(html: string): seq[XmlNode] =
  let document = parseHtml(html)
  var pending = @[document]
  while pending.len > 0:
    let node = pending.pop()
    if node.kind != xnElement: continue
    if node.tag.toLowerAscii == "script": result.add node
    for child in node: pending.add child

type
  StyleElement* = object
    ## One `<style>` element of a page, as `styleElements` found it.
    body*: string
      ## The exact text between its start and end tags.
    foreign*: bool
      ## Inside inline `<svg>` or `<math>`, where the HTML parser treats the
      ## text as markup (character references, CDATA) instead of raw text.

proc tagEnd(html: string; start: int): int =
  ## The index of the `>` that ends the tag whose attributes start at
  ## `start` (a `>` inside a quoted attribute value does not), or -1.
  var quote = '\0'
  for i in start ..< html.len:
    let c = html[i]
    if quote != '\0':
      if c == quote: quote = '\0'
    elif c in {'"', '\''}: quote = c
    elif c == '>': return i
  -1

proc endTag(html, lower, name: string; start: int): int =
  ## The index of the first `</name` at or after `start` that ends a raw-text
  ## element: compared without case and followed by whitespace, `/` or `>`
  ## (https://html.spec.whatwg.org/multipage/parsing.html#appropriate-end-tag-token).
  ## -1 when the element runs to the end of the document.
  var at = start
  while true:
    at = lower.find("</" & name, at)
    if at < 0: return -1
    let after = at + 2 + name.len
    if after < html.len and html[after] in {'\t', '\n', '\f', '\r', ' ', '/', '>'}: return at
    at = after

proc styleElements*(html: string): tuple[styles: seq[StyleElement], rest: string] =
  ## Every `<style>` element of a built page with its exact text, as the
  ## browser's tokenizer delimits it (a `<style>` element is raw text up to
  ## `</style`), which is what a CSP hash source must match
  ## (https://www.w3.org/TR/CSP3/#match-element-to-source-list). `rest` is
  ## the page without those elements, for the other checks. Comments and
  ## script contents are skipped, so `<style>` written inside them is not an
  ## element. A tolerant scanner, not a parser: built pages are the output
  ## of the renderer and layouts, and a `<style>` it missed would only be
  ## blocked by the browser (and reported by `inlineStyles` on `rest`).
  let lower = html.toLowerAscii
  var foreignDepth = 0
  var i = 0
  var copied = 0
  while i < html.len:
    if html[i] != '<':
      inc i
      continue
    if html.continuesWith("<!--", i):
      let stop = html.find("-->", i + 4)
      if stop < 0: break
      i = stop + 3
      continue
    let closing = i + 1 < html.len and html[i + 1] == '/'
    let nameStart = i + (if closing: 2 else: 1)
    var nameEnd = nameStart
    while nameEnd < html.len and html[nameEnd] in {'a'..'z', 'A'..'Z', '0'..'9', '-', ':'}: inc nameEnd
    if nameEnd == nameStart or html[nameStart] notin Letters:
      inc i
      continue
    let name = lower[nameStart ..< nameEnd]
    let stop = tagEnd(html, nameEnd)
    if stop < 0: break
    let selfClosing = html[stop - 1] == '/'
    if name in ["svg", "math"]:
      if closing: foreignDepth = max(foreignDepth - 1, 0)
      elif not selfClosing: inc foreignDepth
      i = stop + 1
    elif not closing and name == "script":
      let ending = endTag(html, lower, "script", stop + 1)
      i = if ending < 0: html.len else: ending
    elif not closing and name == "style":
      let foreign = foreignDepth > 0
      result.rest.add html[copied ..< i]
      if foreign and selfClosing:
        # `<style/>` in SVG is an empty element; in HTML it is a start tag.
        result.styles.add StyleElement(body: "", foreign: true)
        i = stop + 1
      else:
        let ending = endTag(html, lower, "style", stop + 1)
        if ending < 0:
          result.styles.add StyleElement(body: html[stop + 1 .. ^1], foreign: foreign)
          i = html.len
        else:
          result.styles.add StyleElement(body: html[stop + 1 ..< ending], foreign: foreign)
          let close = tagEnd(html, ending + 2)
          i = if close < 0: html.len else: close + 1
      copied = i
    else:
      i = stop + 1
  result.rest.add html[min(copied, html.len) .. ^1]

proc inlineStyles*(html: string): seq[string] =
  ## Every place a page carries inline CSS, in document order: a `<style>`
  ## element (`"<style> element"`) or a `style` attribute (`"<p style>"`).
  ## A Content-Security-Policy whose `style-src` lacks `'unsafe-inline'`
  ## blocks both (https://www.w3.org/TR/CSP3/#directive-style-src), and a
  ## style attribute cannot be allowed by a hash without `'unsafe-hashes'`.
  ## Inline `<svg>` content counts too: its style attributes are governed by
  ## the page's policy. The build runs it on a page without the `<style>`
  ## elements `styleElements` found, whose hashes the policy carries.
  var pending = @[parseHtml(html)]
  var found: seq[string]
  while pending.len > 0:
    let node = pending.pop()
    if node.kind != xnElement: continue
    let name = node.tag.toLowerAscii
    if name == "style": found.add "<style> element"
    if node.attrs != nil:
      for key, _ in node.attrs.pairs:
        if key.toLowerAscii == "style":
          found.add "<" & name & " style>"
          break
    for i in countdown(node.len - 1, 0): pending.add node[i]
  found

proc isForeignReference*(reference, ownOrigin: string): bool =
  ## Whether `reference` names a resource on another origin than
  ## `ownOrigin` (the site's, as `webOrigin` serialises it): a
  ## protocol-relative URL (`//host/...`), or an absolute URL with a scheme
  ## whose origin is not the site's. A `data:` URL carries its content and
  ## names no origin, so it is not foreign; a relative or root-relative
  ## reference stays on the site.
  let value = reference.strip()
  if value.startsWith("//"): return true
  if value.len == 0 or value[0] notin Letters: return false
  var colon = -1
  for i, c in value:
    if c == ':':
      colon = i
      break
    if c notin {'a'..'z', 'A'..'Z', '0'..'9', '+', '-', '.'}: return false
  if colon < 0: return false
  if value[0 ..< colon].toLowerAscii == "data": return false
  ownOrigin.len == 0 or webOrigin(value) != ownOrigin

proc externalStylesheets*(html, ownOrigin: string): seq[string] =
  ## Every `<link rel="stylesheet">` of a built page whose `href` is on
  ## another origin (`isForeignReference`), as `<link rel="..." href="...">`,
  ## in document order. The blog's policy has `style-src 'self'`, so the
  ## browser would not apply it (https://www.w3.org/TR/CSP3/#directive-style-src).
  ## `rel` is a set of space-separated keywords compared without case
  ## (https://html.spec.whatwg.org/multipage/links.html#linkTypes).
  var pending = @[parseHtml(html)]
  while pending.len > 0:
    let node = pending.pop()
    if node.kind != xnElement: continue
    if node.tag.toLowerAscii == "link" and node.attrs != nil:
      var rel, href: string
      for key, value in node.attrs.pairs:
        case key.toLowerAscii
        of "rel": rel = value
        of "href": href = value
        else: discard
      if "stylesheet" in rel.toLowerAscii.splitWhitespace() and isForeignReference(href, ownOrigin):
        result.add "<link rel=\"" & rel & "\" href=\"" & href & "\">"
    for i in countdown(node.len - 1, 0): pending.add node[i]

type
  CssReference* = object
    ## A resource a stylesheet loads: an `@import` or a `url()`.
    kind*: string    ## `"@import"` or `"url()"`
    target*: string  ## the URL as written, with CSS escapes decoded

proc cssEscape(css: string; i: var int; text: var string) =
  ## Decode the escape at `css[i]` (a backslash) into `text`, advancing `i`
  ## past it (https://www.w3.org/TR/css-syntax-3/#consume-escaped-code-point).
  inc i
  if i >= css.len: return
  if css[i] in HexDigits:
    var stop = i
    while stop < css.len and stop - i < 6 and css[stop] in HexDigits: inc stop
    var code = 0
    try: code = parseHexInt(css[i ..< stop])
    except ValueError: discard
    text.add(if code == 0 or code > 0x10FFFF or code in 0xD800 .. 0xDFFF: "�"
      else: $Rune(code))
    i = stop
    if i < css.len and css[i] in {' ', '\t', '\n', '\r', '\f'}: inc i
  elif css[i] == '\n': inc i  # a line continuation inside a string
  else:
    text.add css[i]
    inc i

proc cssString(css: string; i: var int): string =
  ## The string token starting at the quote `css[i]`; `i` ends past it.
  let quote = css[i]
  inc i
  while i < css.len and css[i] != quote and css[i] != '\n':
    if css[i] == '\\': cssEscape(css, i, result)
    else:
      result.add css[i]
      inc i
  if i < css.len and css[i] == quote: inc i

proc cssReferences*(css: string): seq[CssReference] =
  ## The `@import` and `url()` targets of a stylesheet, in order, as CSS
  ## Syntax tokenizes them (https://www.w3.org/TR/css-syntax-3/#tokenization):
  ## comments and strings are skipped except where they are a target,
  ## `url(` takes a quoted or an unquoted URL, and `@import` takes a string
  ## or a `url()` (https://www.w3.org/TR/css-cascade-5/#at-import). A
  ## tolerant scanner for a warning, not a validator.
  var i = 0
  var importing = false
  while i < css.len:
    let c = css[i]
    if c == '/' and i + 1 < css.len and css[i + 1] == '*':
      let stop = css.find("*/", i + 2)
      i = if stop < 0: css.len else: stop + 2
    elif c in {'"', '\''}:
      let text = cssString(css, i)
      if importing:
        result.add CssReference(kind: "@import", target: text)
        importing = false
    elif c == '\\':
      var ignored = ""
      cssEscape(css, i, ignored)
    elif c == '@' or c in IdentStartChars:
      let start = i
      inc i
      while i < css.len and css[i] in IdentChars + {'-'}: inc i
      let word = css[start ..< i].toLowerAscii
      if word == "@import":
        importing = true
      elif word == "url" and i < css.len and css[i] == '(':
        inc i
        while i < css.len and css[i] in {' ', '\t', '\n', '\r', '\f'}: inc i
        var target = ""
        if i < css.len and css[i] in {'"', '\''}:
          target = cssString(css, i)
        else:
          while i < css.len and css[i] != ')':
            if css[i] == '\\': cssEscape(css, i, target)
            else:
              target.add css[i]
              inc i
          target = target.strip()
        while i < css.len and css[i] != ')': inc i
        if i < css.len: inc i
        result.add CssReference(kind: if importing: "@import" else: "url()", target: target)
        importing = false
    elif c in {';', '{', '}'}:
      importing = false
      inc i
    else:
      inc i
