// The browser half of tests/analytics_browser.nim: does an analytics beacon
// that sends its data to another origin work under the Content-Security-
// Policy the build generates?
//
// Reads {"program": <compiled site program>, "root": <site>, "page":
// <relative page path>} on stdin. Starts a stand-in analytics origin on
// loopback HTTPS (another port is another origin; a beacon src must be
// https), which serves `/beacon.js` and
// records each POST to `/collect`. Then, for each case, appends an
// `[output.analytics]` table naming that origin to the site's `site.toml`,
// builds the site with the real site program, serves the output with its
// `_headers` applied as Cloudflare Pages applies them
// (tests/pages_headers.mjs), and opens the page in the dev shell's pinned
// Playwright Chromium. Each case reports whether the beacon's request
// arrived and which Content-Security-Policy violations the browser reported
// (`securitypolicyviolation`, https://www.w3.org/TR/CSP3/#violation-events).
//
// The stand-in origin is a fake analytics vendor. It is justified: the test
// is about the policy the build writes, which names the origin the site
// configures, and a test must never contact a real vendor; what the browser
// enforces is the same for any origin. The stand-in's script does what the
// vendors' beacons do (Cloudflare's uses `navigator.sendBeacon`,
// https://developers.cloudflare.com/web-analytics/faq/): it posts to its own
// origin. Requests to any origin other than the site and the stand-in are
// refused, so nothing leaves the machine.
//
// Writes one line of JSON, {"cases": [{"name", "received", "violations",
// "policy"}]}.

import { createServer } from "node:https";
import {
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
  existsSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { execFileSync } from "node:child_process";
import { serve } from "./pages_headers.mjs";

const input = JSON.parse(readFileSync(0, "utf8"));
const driverDir = process.env.PLAYWRIGHT_CORE_PATH ?? "";
if (!existsSync(join(driverDir, "index.mjs")))
  throw new Error(`no playwright-core at ${driverDir}`);
const { chromium } = await import(
  pathToFileURL(join(driverDir, "index.mjs")).href
);

// The stand-in analytics vendor. Beacon `src` must be an https URL, so the
// stand-in is HTTPS on loopback with a certificate generated for this run.
// The browser context ignores that certificate; nothing is trusted outside it.
const received = [];
const certDir = mkdtempSync(join(tmpdir(), "isonim-blog-beacon-"));
execFileSync(
  "openssl",
  [
    "req",
    "-x509",
    "-newkey",
    "rsa:2048",
    "-keyout",
    join(certDir, "key.pem"),
    "-out",
    join(certDir, "cert.pem"),
    "-days",
    "1",
    "-nodes",
    "-subj",
    "/CN=127.0.0.1",
    "-addext",
    "subjectAltName=IP:127.0.0.1",
  ],
  { stdio: "ignore" },
);
const vendor = createServer(
  {
    key: readFileSync(join(certDir, "key.pem")),
    cert: readFileSync(join(certDir, "cert.pem")),
  },
  (request, response) => {
    if (request.method === "GET" && request.url === "/beacon.js") {
      response.writeHead(200, { "content-type": "text/javascript" });
      response.end(
        `navigator.sendBeacon(new URL("/collect", document.currentScript.src).href, ` +
          `"page=" + location.pathname);`,
      );
    } else if (request.method === "POST" && request.url === "/collect") {
      let body = "";
      request.on("data", (chunk) => (body += chunk));
      request.on("end", () => {
        received.push(body);
        response.writeHead(204);
        response.end();
      });
    } else {
      response.writeHead(404);
      response.end();
    }
  },
);
await new Promise((resolve) => vendor.listen(0, "127.0.0.1", resolve));
const vendorOrigin = `https://127.0.0.1:${vendor.address().port}`;

const siteToml = readFileSync(join(input.root, "site.toml"), "utf8");
const cases = [
  {
    name: "connect_origins lists the beacon's origin",
    table: `[output.analytics]\nprovider = "beacon"\nsrc = "${vendorOrigin}/beacon.js"\nconnect_origins = ["${vendorOrigin}"]\n`,
  },
  {
    name: "control: without connect_origins",
    table: `[output.analytics]\nprovider = "beacon"\nsrc = "${vendorOrigin}/beacon.js"\n`,
  },
];

const browser = await chromium.launch();
const results = [];
try {
  for (const testCase of cases) {
    writeFileSync(
      join(input.root, "site.toml"),
      `${siteToml}\n${testCase.table}`,
    );
    const output = join(input.root, "public-" + results.length);
    execFileSync(input.program, [output, "--root", input.root], {
      stdio: ["ignore", "ignore", "inherit"],
    });
    const policy = readFileSync(join(output, "_headers"), "utf8")
      .split("\n")
      .find((line) => line.includes("Content-Security-Policy:"))
      ?.trim();
    const server = await serve(output);
    const origin = `http://127.0.0.1:${server.address().port}`;
    const context = await browser.newContext({ ignoreHTTPSErrors: true });
    await context.route("**/*", (route) => {
      const url = route.request().url();
      return url.startsWith(origin + "/") || url.startsWith(vendorOrigin + "/")
        ? route.continue()
        : route.abort();
    });
    // Init scripts are not subject to the page's policy.
    await context.addInitScript(() => {
      globalThis.__cspViolations = [];
      document.addEventListener("securitypolicyviolation", (event) =>
        globalThis.__cspViolations.push(
          `${event.effectiveDirective} ${event.blockedURI || "(inline)"}`,
        ),
      );
    });
    const page = await context.newPage();
    const before = received.length;
    const response = await page.goto(`${origin}/${input.page}`, {
      waitUntil: "load",
    });
    const served = (await response.allHeaders())["content-security-policy"];
    // A beacon is sent asynchronously; give it a moment either way.
    for (let i = 0; i < 40 && received.length === before; i++)
      await page.waitForTimeout(50);
    await page.waitForTimeout(200);
    results.push({
      name: testCase.name,
      received: received.length - before,
      violations: await page.evaluate(() => globalThis.__cspViolations),
      policy: served ?? "",
      policyInFile: policy ?? "",
      vendorOrigin,
    });
    await context.close();
    server.close();
  }
} finally {
  await browser.close();
  vendor.close();
  rmSync(certDir, { recursive: true, force: true });
  writeFileSync(join(input.root, "site.toml"), siteToml);
}
console.log(JSON.stringify({ cases: results }));
