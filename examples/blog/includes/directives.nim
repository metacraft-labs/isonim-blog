## This site's `:::pullquote` directive: its Markdown body becomes a
## quotation. A site's includes/directives.nim replaces the theme's.
import isonim/content/[markdown, directives]

proc directives*(): seq[DirectiveRegistration] =
  @[DirectiveRegistration(name: "pullquote",
    render: proc(args, body: string): seq[Block] =
      @[Block(kind: bkBlockquote, quoteBlocks: parseMarkdownDoc(body).blocks)])]
