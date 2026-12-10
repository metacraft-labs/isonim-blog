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
an [external link](https://example.com/), ~~struck-through text~~ and an
autolink: <https://example.com/docs/>.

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

## Code

```nim
proc greet(name: string): string =
  result = "Hello, " & name & "!"

echo greet("reader")
```

```sh
isonim-blog new post "A second post"
```

## Table

| Feature   | Markdown   | Notes                          |
| --------- | ---------- | ------------------------------ |
| Code      | backticks  | inline and fenced              |
| Tables    | pipes      | `\|` writes a pipe in a cell   |
| Footnotes | `[^label]` | numbered in order of reference |

: How three features are written

## Asides and directives

:::note
An aside sets a remark apart from the main text.
:::

:::pullquote
A pull quote comes from this site's own `:::pullquote` directive.
:::

The last paragraph refers to a footnote.[^order]

[^order]: Footnotes are numbered in the order they are first referenced.
