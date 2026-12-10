---
title: A tour of the Markdown
description: Lists, tasks, quotes, code, tables, footnotes, asides and a pull quote
tags: [writing, isonim-blog]
categories: [guides]
series: Getting started
series_order: 1
toc: true
updated: 2026-02-10
---

This post uses each block and inline feature of the Markdown dialect once.

<!--more-->

## Inline text

Text can hold `inline code`, a [link to another post](2026-01-12-welcome.md),
an [external link](https://example.com/), ~~struck-through text~~, an
autolink: <https://example.com/docs/>, and bare addresses that become links
too: https://example.com/guide/, www.example.com and author@example.com.
A symbol reference, [[sym:greet]], is shown as code.

## Lists and tasks

- Write the post
- Preview it with `isonim-blog serve --drafts`
- Publish it

1. Build the site
2. Check it
3. Deploy it

- [x] Draft the outline
- [x] Write the text
- [ ] Ask for a review

## Quotation

> A quotation can hold several paragraphs.
>
> This is the second one.
>
> > And a quotation can hold another.

## Code

```nim
proc greet(name: string): string =
  result = "Hello, " & name & "!"

echo greet("reader")
```

A fence of tildes works too. The attributes after the language are kept
in the source but do not change the page:

<!-- prettier-ignore -->
~~~nim {2} title="greet.nim"
proc greet(name: string): string =
  result = "Hello, " & name & "!"
~~~

```sh
isonim-blog new post "A second post"
```

## Tables

Table: Where three features are written

| Feature | Where        |
| ------- | ------------ |
| Tags    | front matter |
| Maths   | the Markdown |
| Theme   | `site.toml`  |

| Feature   | Markdown   | Notes                          |
| --------- | ---------- | ------------------------------ |
| Code      | backticks  | inline and fenced              |
| Tables    | pipes      | `\|` writes a pipe in a cell   |
| Footnotes | `[^label]` | numbered in order of reference |

: How three features are written

A table without a caption is named after the heading before it:

| Command | Does               |
| ------- | ------------------ |
| `build` | writes the site    |
| `check` | finds broken links |

## Asides and directives

:::note
An aside sets a remark apart from the main text.
:::

:::warning
A warning is an aside too.
:::

:::pullquote
A pull quote comes from this site's own `:::pullquote` directive.
:::

The last paragraph refers to a footnote.[^order]

[^order]: Footnotes are numbered in the order they are first referenced.

    A footnote can hold a second paragraph, indented by four spaces.
