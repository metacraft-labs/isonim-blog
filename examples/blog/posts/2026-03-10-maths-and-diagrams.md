---
title: Maths and diagrams
description: Formulas rendered to MathML and diagrams rendered to SVG when the site is built
tags: [maths, diagrams]
categories: [guides]
series: Getting started
series_order: 2
---

Formulas and diagrams are rendered when the site is built, so the pages
need no script.

<!--more-->

## Maths

Inline maths, such as $e^{i\pi} + 1 = 0$, sits in the line of text, while
"$5 and $10" stays text, as does an escaped \$ sign. A longer inline formula
such as $f(x) = a_0 + a_1 x + a_2 x^2 + a_3 x^3 + a_4 x^4 + a_5 x^5 + a_6 x^6$
breaks across lines after relations and binary operators on narrow screens. A
display formula stands on its own:

$$
\sum_{k=1}^{n} k = \frac{n(n+1)}{2}
$$

A `math` fence is a display formula too:

```math
a^2 + b^2 = c^2
```

## Diagrams

A diagram in D2:

```d2
draft -> post: publish
post -> feed: syndicate
```

And one in Graphviz:

```dot
digraph { rankdir=LR; post -> sitemap; post -> feed }
```
