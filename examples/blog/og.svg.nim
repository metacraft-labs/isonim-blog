## This site's OpenGraph card, which replaces the theme's og.svg.nim: the
## site title in a band, the page title in up to three lines, and the date
## of a post.
import isonim_blog/[model, og]

proc ogImage*(page: Page; site: Site): string =
  result = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1200\" height=\"630\" " &
    "viewBox=\"0 0 1200 630\"><rect width=\"1200\" height=\"630\" fill=\"#203a60\"/>" &
    "<rect width=\"1200\" height=\"120\" fill=\"#facd46\"/>" &
    "<text x=\"80\" y=\"80\" font-family=\"DejaVu Sans\" font-size=\"40\" fill=\"#203a60\">" &
    svgText(site.config.title) & "</text>"
  for i, line in wrapLines(page.title, 28, 3):
    result.add "<text x=\"80\" y=\"" & $(280 + i * 84) & "\" font-family=\"DejaVu Sans\" " &
      "font-size=\"68\" font-weight=\"bold\" fill=\"#ffffff\">" & svgText(line) & "</text>"
  if page.date.len > 0:
    result.add "<text x=\"80\" y=\"570\" font-family=\"DejaVu Sans\" font-size=\"30\" " &
      "fill=\"#facd46\">" & svgText(page.date) & "</text>"
  result.add "</svg>"
