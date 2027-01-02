---
title: Markdown
kind: reference
persona: blog-author
verifies:
  commands:
    - isonim-blog build
    - isonim-blog check
  tests:
    - tests/test_example_blog.nim
    - tests/test_math_diagrams.nim
    - tests/test_theme_kit.nim
  files:
    - examples/blog/posts/2026-02-03-a-tour-of-the-markdown.md
    - examples/blog/posts/2026-03-10-maths-and-diagrams.md
    - examples/blog/posts/2026-04-21-a-walk-in-pictures/index.md
---

# Markdown

Posts, pages and collection entries are Markdown files with
[front matter](configuration.md#front-matter). This page describes the
Markdown that isonim-blog renders: the blocks and inline elements it
interprets, and what it leaves as text. In the example site, the post
[A tour of the Markdown](../../examples/blog/posts/2026-02-03-a-tour-of-the-markdown.md)
uses the text, list, quotation, code, table, footnote and directive
elements, [Maths and diagrams](../../examples/blog/posts/2026-03-10-maths-and-diagrams.md)
the maths and diagrams, and
[A walk in pictures](../../examples/blog/posts/2026-04-21-a-walk-in-pictures/index.md)
the images and figures.

| Element             | Written as                                                              |
| ------------------- | ----------------------------------------------------------------------- |
| Heading             | `#` to `######` at the start of a line, or Setext `===` / `---`         |
| Paragraph           | lines of text, ended by a blank line                                    |
| Emphasis            | `*italic*`, `_italic_`, `**bold**`, `__bold__`, `***bold italic***`     |
| List                | nested bullet (`-`, `*`, `+`) and ordered (`1.`, `1)`) lists            |
| Task                | `- [ ]` or `- [x]` list items (including nested task lists)             |
| Thematic break      | `---`, `***`, or `___` on a line of its own                             |
| Quotation           | lines starting with `>`                                                 |
| Code block          | a fence of three or more backticks or tildes                            |
| Table               | GitHub-flavoured pipe tables, with an optional caption                  |
| Footnote            | `[^label]`, defined by `[^label]: text`                                 |
| Figure              | an image followed by an italic line, or `:::figure`                     |
| Aside and directive | `:::name` … `:::`                                                       |
| Inline code         | backticks                                                               |
| Link and image      | `[text](url "title")`, `[text][ref]`, `[ref][]`, `[ref]`, `![alt](src)` |
| Autolink            | `<https://…>`, or a bare `https://`, `www.` or e-mail address           |
| Struck-through text | `~~text~~`                                                              |
| Symbol reference    | `[[sym:Name]]`, shown as `Name` in inline code                          |
| Maths, diagrams     | `$…$`, `$$…$$` and fences, when [turned on](configuration.md#markdown)  |
| Excerpt marker      | `<!--more-->` on a line of its own                                      |

## Emphasis, lists and thematic breaks

Inline emphasis follows CommonMark 0.31.2 delimiter-run rules: `*italic*` and
`_italic_` render as `<em>`, `**bold**` and `__bold__` render as `<strong>`,
and nested combinations such as `***bold italic***` and
`**bold *and italic* text**` nest cleanly. Intraword underscores such as
`foo_bar_baz` stay literal text, as do unmatched delimiters and delimiters
inside inline code or maths.

Bullet (`-`, `*`, `+`) and ordered (`1.`, `1)`) lists nest based on
indentation, supporting mixed bullet/ordered nesting, custom ordered start
numbers, tight and loose spacing, and nested task lists (`- [x]`, `- [ ]`)
where each checkbox keeps its own accessible label.

A line of three or more matching `-`, `*` or `_` characters (with optional
spaces between them and at most three leading spaces) renders a thematic break
(`<hr>`). A line of `===` or `---` directly under a paragraph (with no blank
line and no spaces between the characters) is a Setext `<h1>` or `<h2>`
heading instead.

## What stays text

The dialect builds on [CommonMark](https://commonmark.org/) with a few
deliberate boundaries:

- code indented by four spaces: write a fenced code block instead;
- raw HTML tags stay strictly escaped (`<div>`, `<script>`, and other HTML
  tags appear as literal escaped text, never as unescaped markup), and an HTML
  comment on a line of its own is dropped. A line that starts with `<` and a
  capital letter is read as a component, which isonim-blog does not render,
  and fails the build;
- quotation marks, dashes and ellipses, which are not converted to their
  typographic forms.

## Headings and the table of contents

Every heading gets an `id` made from its text: lower-case letters and
digits, with every other run of characters turned into `-`, and `-2`, `-3`
added when two headings would get the same one. `## Getting started`
becomes `<h2 id="getting-started">`, so `[setup](#getting-started)` links to
it. The ID of a heading changes when its text changes.

With `toc: true` in its front matter, a page's content starts with a list of
links to its headings, nested by level.

## Links

Both inline links (`[text](url "title")`) and CommonMark reference-style links
are supported: full (`[label][ref]`), collapsed (`[label][]`), and shortcut
(`[label]`), resolved case-insensitively against `[ref]: url "title"` (also
`'title'`, `(title)`, and `<url>`) definitions anywhere in the file. Link
reference definitions are omitted from the rendered output, and undefined
reference labels stay literal text:

```markdown
Read [the welcome post][welcome], [CommonMark][], or [Nim].

[welcome]: 2026-01-12-welcome.md "Welcome"
[commonmark]: https://commonmark.org/
[nim]: https://nim-lang.org/
```

A link to another Markdown file of the site, such as
`[the welcome post](2026-01-12-welcome.md)` or `[welcome]: 2026-01-12-welcome.md`,
is written with that page's URL. `isonim-blog check` reports every link on the
site that names no built file, and every `#fragment` that names no `id` on its
page (see [`check`](writing-and-previewing.md#check)).

## Images and figures

`![A green hill under a blue sky](photo.png)` shows an image, with the
description as its alt text. `![](rule.png){decorative}` marks an image
that adds nothing a reader would miss, written with `alt=""`; a plain
`![](photo.png)` fails the build (see
[Images and OpenGraph images](building-a-site.md#images-and-opengraph-images)).

An image on a line of its own followed by a line in italics, with or
without a blank line between, is a figure, and the italic line is its
caption:

```markdown
![A green hill under a blue sky](hill.png)

_The hill at the start of the walk._
```

`:::figure` does the same with the image on its first line and the caption
after it:

```markdown
:::figure
![A route drawn as a line](route.svg)
The route, drawn as a vector image.
:::
```

Both become `<figure>` with a `<figcaption>`. An image on its own without a
caption stays in a paragraph.

## Code and syntax highlighting

A fenced code block keeps its text verbatim and highlights known languages at
build time, with zero inline `style` attributes and zero client JavaScript.
The word after the opening fence is its language, written as the class
`language-<name>` of its `<code>` element:

````markdown
```rust {1,3-4} diff title="src/main.rs"
+fn main() { // greet
-let count = 42;
  let label = "hello";
}
```
````

Every code block uses `<pre tabindex="0">`, so a line wider than the column
can scroll inside the block and be reached from the keyboard (see
[Themes](themes.md#long-code-lines-and-wide-tables)).

The built-in tokeniser supports 16 languages (matched case-insensitively):

| Language     | Aliases                                |
| ------------ | -------------------------------------- |
| `nim`        |                                        |
| `bash`       | `sh`, `shell`                          |
| `json`       |                                        |
| `typescript` | `ts`, `tsx`, `js`, `jsx`, `javascript` |
| `c`          | `h`                                    |
| `cpp`        | `c++`, `cxx`, `hpp`                    |
| `rust`       | `rs`                                   |
| `python`     | `py`                                   |
| `nix`        |                                        |
| `toml`       |                                        |
| `yaml`       | `yml`                                  |
| `go`         | `golang`                               |
| `diff`       | `patch`                                |
| `console`    | `shell-session`, `shellsession`        |
| `lean`       | `lean4`                                |
| `solidity`   | `sol`                                  |

An unrecognised language name renders as plain text without error. Recognised
tokens are wrapped in `<span class="tok-*">` elements (`tok-keyword`,
`tok-string`, `tok-comment`, `tok-number`, `tok-added`, `tok-removed`,
`tok-meta`), and plain runs stay bare text so colours come exclusively from
the theme's stylesheet.

Attributes after the language add line decorations and titles:

- `{1,3-5}` highlights the listed 1-based lines or inclusive ranges by
  wrapping each line in `<span class="code-line">` and adding
  `code-line-highlight` to the selected lines.
- `diff` marks lines starting with `+` with `code-line-added` and lines
  starting with `-` with `code-line-removed`, and combines with `{...}` line
  highlights.
- `title="path/to/file"` wraps the block in
  `<div class="code-block"><div class="code-title">…</div><pre tabindex="0">…</pre></div>`.

## Quotations

Lines starting with `>` are a quotation, which can hold several paragraphs
(a line holding only `>` separates them) and other blocks. `> >` nests a
quotation in another; a blank line without `>` ends a quotation, so two
quotations can follow each other.

## Tables and captions

Tables are GitHub-flavoured Markdown tables. A caption is a paragraph that
starts with `Table:` (or `table:`, or a colon and a space), directly above
or below the table, with or without a blank line between. The syntax is
Pandoc's (<https://pandoc.org/MANUAL.html#extension-table_captions>), and
Quarto uses it too, so the same file reads the same in those tools:

```markdown
| Release | Date       |
| ------- | ---------- |
| 1.0     | 2024-01-10 |

: Releases so far
```

A cell holds inline Markdown, as in
[GFM](https://github.github.com/gfm/#tables-extension-): code, links,
autolinks and struck-through text render in cells whether or not maths is
on, and a link in a cell is checked like any other. A pipe ends the cell,
even inside backticks; write `\|` for a pipe in a cell, inside code too.
With maths on, a formula keeps its pipes (`$|x|$`).

The caption's marker is removed and the rest of the paragraph, inline markup
included, becomes the table's `<caption>`. A caption above the table wins
over one below it, and a caption paragraph between two tables belongs to
the first. A paragraph that starts with `Table:` but is not next to a table
stays an ordinary paragraph, as does `:` followed by anything but a space
(so `:smile:` is safe).

Every table sits in a focusable scroll region (see
[Themes](themes.md#long-code-lines-and-wide-tables)), and a screen reader
announces that region by name, so every region on a page gets a different
one:

- a captioned table's region is named by its caption;
- a table without a caption is named after the nearest heading before it,
  `Table: Installation`, or `Table` when no heading comes first;
- a name that is already taken on the page gets a number: `Table (2)`,
  `Installation (2)`.

On listing pages, which show the excerpts of several posts, each excerpt's
tables are named after the post's title unless the excerpt has a heading of
its own, and the names stay different across all the excerpts and from
every post's content, so an excerpt keeps its name apart on any page that
prints it (see [Themes](themes.md#layouts-and-what-layouts-see)). Give a
table a caption when the reader needs to know what it holds before reading
it; the generated names are a fallback.

## Footnotes

`[^label]` refers to a footnote, defined anywhere in the file by a line
starting with `[^label]:`. Lines indented by four spaces continue the
definition. Footnotes are numbered in the order they are first referenced
and collected at the end of the page, each with a link back to every place
that refers to it. A reference to a label with no definition stays text.

```markdown
The last paragraph refers to a footnote.[^order]

[^order]: Footnotes are numbered in the order they are first referenced.
```

## Asides and directives

A block between `:::name` and `:::` is a directive. `:::figure` is a
figure (see [Images and figures](#images-and-figures)). A directive that
neither the theme nor the site registers, such as `:::note` or
`:::warning`, is an aside, written as `<aside>`, which sets a remark apart
from the text around it:

```markdown
:::note
An aside sets a remark apart from the main text.
:::
```

A theme or a site adds directives of its own in `includes/directives.nim`,
and a site's file replaces the theme's (see
[Themes](themes.md#themetoml)). The example site's
[`includes/directives.nim`](../../examples/blog/includes/directives.nim)
adds `:::pullquote`. The names `tabs`, `cards`, `hero`, `button`, `faq`,
`form` and `video` are reserved for directives isonim-blog does not render:
a page that uses one fails the build.

## Excerpts

A page's excerpt is the part before a line holding only `<!--more-->`, or
its first paragraph when there is no such line; an `excerpt` key in the
front matter replaces both. Listing pages show excerpts, and a page without
a `description` gets its excerpt as its meta description (see
[Descriptions](configuration.md#descriptions)). Footnotes the excerpt refers
to stay with it.

## Maths

With `math = true` in [`[markdown]`](configuration.md#markdown), maths is
rendered at build time to
[MathML](https://developer.mozilla.org/en-US/docs/Web/MathML), which current
browsers lay out natively, so a page needs no maths script, stylesheet or
font:

````markdown
Inline maths, such as $e^{i\pi} + 1 = 0$, sits in the line of text.

$$
\sum_{k=1}^{n} k = \frac{n(n+1)}{2}
$$

```math
a^2 + b^2 = c^2
```
````

A single dollar opens inline maths only when a non-space follows it, and
closes it only after a non-space, so "$5 and $10" stays text; `\$` is a
literal dollar. Maths is off by default, so a site that does not turn it on
keeps every dollar sign as written. The renderer is the
[KaTeX command-line tool](https://katex.org/docs/cli) with MathML output.
KaTeX features outside [MathML Core](https://www.w3.org/TR/mathml-core/)
(`\cancel`, bold or double-struck letters, aligned matrices) are refused
rather than shown wrongly.

A display formula wider than the page's column scrolls sideways inside its
own box, which the keyboard can reach, rather than widening the page. A long
inline formula wraps onto the next line instead, after each top-level
relation (`=`, `<`, `\to`) and binary operation (`+`, `-`, `\times`) outside
brackets, where TeX breaks a formula in running text. Two browser limits
remain: Safari lays inline MathML out on one line regardless of CSS, so a
long inline formula still widens the page there, and a single unbreakable
piece wider than the column (such as a wide fraction) cannot wrap either
(see [Themes](themes.md#maths-and-diagrams)).

## Diagrams

`diagrams` lists the fenced diagram languages to render, at build time, to
inline SVG: `d2` ([D2](https://d2lang.com/)) and `dot`
([Graphviz](https://graphviz.org/doc/info/lang.html)):

````markdown
```d2
draft -> post: publish
```

```dot
digraph { post -> feed }
```
````

With `diagrams` empty, such fences stay code blocks. With it set, a fence of
a language it does not list is an error, since the site asked for diagrams
to be drawn and left that language out. D2 imports (`@file`) are refused: a
diagram is drawn from its fence alone. Rendered diagrams are cached by
content under `build/isonim-blog/diagrams/`. Their colours are CSS custom
properties a theme sets (see [Themes](themes.md#maths-and-diagrams)).

An invalid formula or diagram fails the build, naming the file and the line
of its opening delimiter or fence. KaTeX, D2 and Graphviz come with
isonim-blog: the dev shell, the packaged CLI and the Nix builder inject them
by path (`ISONIM_BLOG_KATEX`, `ISONIM_BLOG_D2`, `ISONIM_BLOG_DOT`); none is
looked up on `PATH`, and a site that uses none of them needs none of them.

Neither needs `'unsafe-inline'` (see
[Zero JavaScript by default](building-a-site.md#zero-javascript-by-default)):
MathML carries no styles, and a diagram's SVG has no `style` attribute. Its
rules are in a `<style>` element inside the SVG, which the build allows by
its hash, so a page with diagrams gets a policy rule of its own.
