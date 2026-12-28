// A loopback static host for the browser tests (the theme conformance kit,
// tests/theme_kit_browser.mjs, and the analytics check,
// tests/analytics_browser.mjs): it serves a built site with clean URLs, as
// a static host does, and with the response headers of the site's
// `_headers` file, applied as Cloudflare Pages applies them, so the
// generated Content-Security-Policy is enforced by the browser.

import { createServer } from "node:http";
import { readFileSync, existsSync, statSync } from "node:fs";
import { join, normalize, extname, sep } from "node:path";

export const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".avif": "image/avif",
  ".webp": "image/webp",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".gif": "image/gif",
  ".xml": "application/xml",
  ".json": "application/json",
  ".txt": "text/plain; charset=utf-8",
  ".woff2": "font/woff2",
};

// The file a request path names under `root`: `/x/` is `/x/index.html`.
export function fileFor(root, urlPath) {
  let path;
  try {
    path = decodeURIComponent(urlPath.split("?")[0].split("#")[0]);
  } catch {
    return null;
  }
  if (path.endsWith("/")) path += "index.html";
  const full = normalize(join(root, path));
  if (full !== root && !full.startsWith(root + sep)) return null;
  if (!existsSync(full) || !statSync(full).isFile()) return null;
  return full;
}

// The rules of a Cloudflare Pages `_headers` file
// (https://developers.cloudflare.com/pages/configuration/headers/): a line
// that starts without indentation is a URL pattern (`*` matches anything,
// `:name` one path segment), the indented `Name: value` lines under it are
// its headers, and `! Name` removes a header an earlier rule set. Patterns
// here are paths; the kit serves one origin. Comments start with `#`.
export function headerRules(root) {
  const file = join(root, "_headers");
  if (!existsSync(file)) return [];
  const rules = [];
  for (const line of readFileSync(file, "utf8").split(/\r?\n/)) {
    if (line.trim() === "" || line.trimStart().startsWith("#")) continue;
    if (!/^\s/.test(line)) {
      const source = line
        .trim()
        .split(/(\*|:[A-Za-z_]\w*)/)
        .map((part) =>
          part === "*"
            ? ".*"
            : part.startsWith(":")
              ? "[^/]+"
              : part.replace(/[.+?^${}()|[\]\\]/g, "\\$&"),
        )
        .join("");
      rules.push({ pattern: new RegExp(`^${source}$`), set: [], detach: [] });
    } else if (rules.length > 0) {
      const text = line.trim();
      if (text.startsWith("!")) {
        rules.at(-1).detach.push(text.slice(1).trim().toLowerCase());
      } else {
        const colon = text.indexOf(":");
        if (colon > 0)
          rules
            .at(-1)
            .set.push([
              text.slice(0, colon).trim().toLowerCase(),
              text.slice(colon + 1).trim(),
            ]);
      }
    }
  }
  return rules;
}

// The headers the rules give a request path: values of a header set by
// several matching rules are joined with ", ", as Pages does.
export function headersFor(rules, urlPath) {
  const path = urlPath.split("?")[0].split("#")[0];
  const headers = {};
  for (const rule of rules) {
    if (!rule.pattern.test(path)) continue;
    for (const [name, value] of rule.set)
      headers[name] = name in headers ? `${headers[name]}, ${value}` : value;
    for (const name of rule.detach) delete headers[name];
  }
  return headers;
}

export function serve(root) {
  const rules = headerRules(root);
  const server = createServer((request, response) => {
    const file = fileFor(root, request.url ?? "/");
    if (file === null) {
      response.writeHead(404, { "content-type": "text/plain" });
      response.end("not found");
      return;
    }
    response.writeHead(200, {
      ...headersFor(rules, request.url ?? "/"),
      "content-type":
        TYPES[extname(file).toLowerCase()] ?? "application/octet-stream",
    });
    response.end(readFileSync(file));
  });
  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => resolve(server));
  });
}
