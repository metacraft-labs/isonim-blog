## `[output] analytics`: which analytics script a site's pages carry, and
## the origins the Content-Security-Policy must allow for it.
##
## The providers:
##
## * `none` (the default): no script.
## * `custom`: an inline `snippet`, allowed by its hash.
## * `beacon`: an external script at `src`, a root-relative path or an
##   `https` URL with a host. The policy allows it by that URL or its
##   origin, or by `'self'` when the path is on the site.
## * `cloudflare`, `plausible` and `google`: built-in providers. Each writes
##   its vendor's documented snippet and adds the vendor's documented origins
##   to `script-src`, `connect-src` and, where the vendor asks for it,
##   `img-src` (the origins and their sources are in `vendorOrigins`).
##
## Every provider except `none` also takes `connect_origins`, a list of
## further origins the script sends data to, validated and normalised as
## `[images] remote_origins` are. They follow the vendor's origins in
## `connect-src`, with duplicates removed.
##
## Values written into a script or into `script-src` (a token, an ID, a
## beacon URL) are checked against the format that value has, so nothing
## from `site.toml` can end a string, add a directive or inject code.
## Backend-independent; errors are `ValueError`s whose message names the key.
import std/[json, strutils]
import isonim/static/scripts
from isonim/static/urls import parseWebOrigin, webOrigin

type
  AnalyticsSetup* = object
    ## What `[output] analytics` asks for, checked.
    provider*: string
      ## `none`, `custom`, `beacon`, `cloudflare`, `plausible` or `google`.
    scripts*: seq[PageScript]
      ## The scripts every page carries for it (role `srAnalytics`, which
      ## every script policy keeps), in document order.
    scriptOrigins*: seq[string]
      ## A built-in provider's script origins: the policy allows its scripts
      ## by these origins rather than by their URLs.
    connectOrigins*: seq[string]
      ## The vendor's `connect-src` origins, then `connect_origins`.
    imageOrigins*: seq[string]
      ## The vendor's `img-src` origins.

const
  analyticsProviders* = ["none", "custom", "beacon", "cloudflare", "plausible", "google"]

  cloudflareScript = "https://static.cloudflareinsights.com/beacon.min.js"
    ## Cloudflare Web Analytics' beacon. The site token is passed in the
    ## query string, the form Cloudflare documents for loading the beacon
    ## without the `data-cf-beacon` attribute
    ## (https://developers.cloudflare.com/web-analytics/faq/, "Can I add Web
    ## Analytics to my site using a tag manager").

  plausibleInit = "window.plausible=window.plausible||function(){(plausible.q=plausible.q||[])" &
    ".push(arguments)},plausible.init=plausible.init||function(i){plausible.o=i||{}};plausible.init()"
    ## The inline part of Plausible's per-site snippet (October 2025 script):
    ## a queue for calls made before the script loads, then `init()` with
    ## the default options (https://plausible.io/docs/script-update-guide,
    ## https://plausible.io/docs/script-extensions).

  googleTagScript = "https://www.googletagmanager.com/gtag/js?id="
    ## The Google tag (gtag.js) for a Google Analytics 4 measurement ID
    ## (https://developers.google.com/tag-platform/gtagjs).

proc vendorOrigins*(provider: string): tuple[script, connect, image: seq[string]] =
  ## The origins a built-in provider's snippet needs, as each vendor's CSP
  ## documentation lists them (read 2026-11-03):
  ##
  ## * `cloudflare`: `script-src https://static.cloudflareinsights.com` and,
  ##   for a manually embedded beacon (which this is), `connect-src
  ##   https://cloudflareinsights.com`, where it posts to `/cdn-cgi/rum`
  ##   (https://developers.cloudflare.com/web-analytics/faq/, "What do I
  ##   need to add to my Content Security Policy";
  ##   https://developers.cloudflare.com/fundamentals/reference/policies-compliances/content-security-policies/).
  ##   Cloudflare writes the hosts without a scheme; the beacon is served
  ##   only over HTTPS, so the origins are written with `https:`.
  ## * `plausible`: `https://plausible.io` for the script and for the
  ##   events (https://plausible.io/docs/troubleshoot-integration, "Does
  ##   your site use a Content Security Policy?", which says to allow
  ##   `plausible.io` without naming directives; the default event
  ##   endpoint is `https://plausible.io/api/event`,
  ##   https://plausible.io/docs/script-extensions).
  ## * `google`: Google Analytics "without any Ads features":
  ##   `script-src https://www.googletagmanager.com`, `img-src
  ##   https://www.googletagmanager.com https://*.google-analytics.com`,
  ##   `connect-src https://www.googletagmanager.com
  ##   https://*.google-analytics.com https://*.google.com`
  ##   (https://developers.google.com/tag-platform/security/guides/csp,
  ##   "Google Analytics"). The guide's fuller list for Ads features names
  ##   every Google top-level domain one by one, which a site that uses
  ##   them adds itself.
  case provider
  of "cloudflare":
    (@["https://static.cloudflareinsights.com"], @["https://cloudflareinsights.com"], @[])
  of "plausible":
    (@["https://plausible.io"], @["https://plausible.io"], @[])
  of "google":
    (script: @["https://www.googletagmanager.com"],
      connect: @["https://www.googletagmanager.com", "https://*.google-analytics.com", "https://*.google.com"],
      image: @["https://www.googletagmanager.com", "https://*.google-analytics.com"])
  else: (@[], @[], @[])

proc analyticsError(message: string) {.noreturn.} =
  raise newException(ValueError, message)

proc stringKey(table: JsonNode; key: string): string =
  if not table.hasKey(key): return ""
  if table[key].kind != JString: analyticsError("output.analytics." & key & " must be a string")
  table[key].getStr

proc required(table: JsonNode; provider, key, example: string): string =
  result = stringKey(table, key).strip()
  if result.len == 0:
    analyticsError(provider & " analytics requires " & key & ", as in " & example)

proc cloudflareToken(value: string): string =
  ## The site token, as Cloudflare's dashboard shows it (32 hexadecimal
  ## digits today). Letters and digits only: it is written into a URL.
  if value.len > 128 or not value.allCharsInSet({'a'..'z', 'A'..'Z', '0'..'9'}):
    analyticsError("output.analytics.token must be the site token Cloudflare shows " &
      "(letters and digits), not " & value)
  value

proc plausibleScript(value: string): string =
  ## The site's own script, `https://plausible.io/js/pa-<id>.js`, which
  ## Plausible shows under Site Installation since October 2025. The older
  ## `script.js` needs a `data-domain` attribute, which this snippet does
  ## not write.
  const prefix = "https://plausible.io/js/pa-"
  let id = if value.startsWith(prefix) and value.endsWith(".js"):
      value[prefix.len ..< value.len - 3] else: ""
  if id.len == 0 or not id.allCharsInSet({'a'..'z', 'A'..'Z', '0'..'9', '_', '-'}):
    analyticsError("output.analytics.src must be the site's Plausible script, " &
      "https://plausible.io/js/pa-<id>.js (Site Installation in Plausible's site settings), not " & value)
  value

proc beaconSrc(value: string): string =
  ## A beacon's script address: a root-relative path (`/beacon.js`) or an
  ## absolute `https` URL with a host (`webOrigin` accepts the authority).
  ## The address is copied into a script element and, for https, into
  ## `script-src`, so whitespace, `;`, `,`, quotes and control characters
  ## are refused: any of them would add a source or another directive. A
  ## backslash is refused too: browsers read it as `/` in an http(s) URL, so
  ## `/\host/a.js` would load from another host
  ## (https://url.spec.whatwg.org/#relative-slash-state).
  proc reject() {.noreturn.} =
    analyticsError("output.analytics.src must be a root-relative path (/beacon.js) or an " &
      "https URL with a host (https://example.com/script.js), not " & value)
  for c in value:
    if c <= ' ' or c == '\x7f' or c in {'\'', '"', ';', ',', '\\'}: reject()
  if value.len > 0 and value[0] == '/' and not value.startsWith("//"): return value
  if webOrigin(value).startsWith("https://"): return value
  reject()

proc googleMeasurementId(value: string): string =
  ## A Google Analytics 4 measurement ID: `G-` and capital letters and
  ## digits (https://support.google.com/analytics/answer/12270356).
  let id = value.toUpperAscii
  if not id.startsWith("G-") or id.len < 3 or id.len > 32 or
      not id[2 .. ^1].allCharsInSet({'A'..'Z', '0'..'9'}):
    analyticsError("output.analytics.id must be a Google Analytics 4 measurement ID " &
      "such as G-ABC123XYZ, not " & value)
  id

proc addOrigin(list: var seq[string]; origin: string) =
  if origin notin list: list.add origin

proc parseAnalytics*(table: JsonNode): AnalyticsSetup =
  ## The checked setup of an `[output] analytics` table (`nil` or empty:
  ## `none`). Keys a provider does not use are kept in the table and
  ## ignored, as unknown keys elsewhere in `site.toml` are.
  if table.isNil or table.kind == JNull: return AnalyticsSetup(provider: "none")
  if table.kind != JObject: analyticsError("output.analytics must be a table")
  result.provider = stringKey(table, "provider")
  if result.provider.len == 0: result.provider = "none"
  case result.provider
  of "none": discard
  of "custom":
    let snippet = stringKey(table, "snippet")
    if snippet.len == 0: analyticsError("custom analytics requires snippet (JavaScript body)")
    result.scripts.add inlineScript(snippet, role = srAnalytics, slot = ssHeadEnd)
  of "beacon":
    let src = stringKey(table, "src")
    if src.len == 0: analyticsError("beacon analytics requires src")
    result.scripts.add externalScript(beaconSrc(src), role = srAnalytics)
  of "cloudflare":
    let token = cloudflareToken(required(table, "cloudflare", "token",
      "{ provider = \"cloudflare\", token = \"<site token>\" }"))
    result.scripts.add externalScript(cloudflareScript & "?token=" & token, role = srAnalytics)
  of "plausible":
    let src = plausibleScript(required(table, "plausible", "src",
      "{ provider = \"plausible\", src = \"https://plausible.io/js/pa-<id>.js\" }"))
    result.scripts.add externalScript(src, role = srAnalytics)
    result.scripts.add inlineScript(plausibleInit, role = srAnalytics, slot = ssHeadEnd)
  of "google":
    let id = googleMeasurementId(required(table, "google", "id",
      "{ provider = \"google\", id = \"G-ABC123XYZ\" }"))
    result.scripts.add externalScript(googleTagScript & id, role = srAnalytics)
    # Google's snippet, with the ID checked above (letters and digits only).
    result.scripts.add inlineScript("window.dataLayer=window.dataLayer||[];" &
      "function gtag(){dataLayer.push(arguments);}gtag('js',new Date());gtag('config','" & id & "');",
      role = srAnalytics, slot = ssHeadEnd)
  else:
    analyticsError("unknown analytics provider " & result.provider & " (output.analytics.provider is one of " &
      analyticsProviders.join(", ") & ")")
  let vendor = vendorOrigins(result.provider)
  result.scriptOrigins = vendor.script
  result.connectOrigins = vendor.connect
  result.imageOrigins = vendor.image
  if table.hasKey("connect_origins"):
    let list = table["connect_origins"]
    if list.kind != JArray: analyticsError("output.analytics.connect_origins must be a list of origins")
    if result.provider == "none" and list.len > 0:
      analyticsError("output.analytics.connect_origins needs a provider: only a page that " &
        "carries a script gets a connect-src")
    for item in list:
      if item.kind != JString: analyticsError("output.analytics.connect_origins must be a list of origins")
      let origin =
        try: parseWebOrigin(item.getStr)
        except ValueError as cause: analyticsError("output.analytics.connect_origins: " & cause.msg)
      result.connectOrigins.addOrigin origin

proc scriptSource*(setup: AnalyticsSetup; src: string): string =
  ## The `script-src` source that allows a built-in provider's script at
  ## `src`: its vendor origin, or "" when `src` is not one of them. A CSP
  ## source expression cannot carry a query string
  ## (https://www.w3.org/TR/CSP3/#grammardef-path-part), which the
  ## Cloudflare and Google script URLs have.
  let origin = webOrigin(src)
  if origin.len > 0 and origin in setup.scriptOrigins: origin else: ""
