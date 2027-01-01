# Development

The repository supplies the site model and the `build` command described in
[Building a site](../users/building-a-site.md), including archives, feeds,
the sitemap, responsive images and OpenGraph images, and the authoring,
preview and check commands of
[Writing and previewing](../users/writing-and-previewing.md) with the
[Cloudflare Pages recipe](../users/deploying-to-cloudflare-pages.md), and
themes as packages with the shipped `themes/minimal` ([Themes](../users/themes.md)).
Start with the commands in [AGENTS.md](../../AGENTS.md).

## Source map

- `src/isonim_blog/model.nim`: backend-independent configuration, front
  matter, permalink and collision rules (tested on C and JavaScript).
- `src/isonim_blog/analytics.nim`: `[output] analytics`, checked: the script
  each provider adds and the origins the policy allows for it, with each
  vendor's documentation cited (backend-independent).
- `src/isonim_blog/inputs.nim`: the native input boundary. It walks only the
  declared directories and decodes TOML with the pinned Python `tomllib`. It
  also resolves the theme (by path, or by package name through
  `ISONIM_BLOG_THEME_PATH` and the shipped `themes/`), reads `theme.toml`,
  merges the theme's defaults under `site.toml` and implements `theme eject`.
- `src/isonim_blog/theme_format.nim`: the backend-independent theme format:
  `theme.toml` validation, default configuration, required keys, and DTCG
  tokens resolved to CSS custom properties and `theme-color` (tested on C and
  JavaScript).
- `src/isonim_blog/program.nim`: generates the layout program from
  `layouts/` and `includes/` (code only) and compiles it once per source hash.
- `src/isonim_blog/archives.nim`: backend-independent navigation (previous,
  next, series), the tag and category indexes and the generated listing pages.
- `src/isonim_blog/syndication.nim`: backend-independent feeds (through
  `isonim/static/feeds`), feed discovery links and JSON-LD.
- `src/isonim_blog/listing.nim`: `ui:` building blocks for listing and post
  navigation layouts, and the built-in listing layout.
- `src/isonim_blog/runtime.nim`: what the compiled program runs; it reads the
  content and exports the site, its feeds and its sitemap through
  `isonim/static`.
- `src/isonim_blog/scaffold.nim`: `new site` (with the templates of the
  generated flake, `repro.nim`, `Justfile` and deploy recipe), `new post`,
  `new page` and `publish-draft`.
- `src/isonim_blog/serve.nim`: `serve`, a configuration of IsoNim's
  `isonim/server/static_dist_dev_server` whose rebuild command is
  `build --incremental`.
- `src/isonim_blog/site_check.nim`: `check`, over the built HTML (tokenized
  by the pinned Python's `html.parser`) and the feeds; `--external` uses curl.
- `src/isonim_blog/cli.nim`: argument parsing and dispatch for every command.
- `src/isonim_blog_prepare.nim`: the preparation step as a separate tool, used
  by the Reprobuild graph and by the Nix `buildSite` wrapper (`nix/site.nix`).
- `themes/minimal/` is the shipped default theme (also a Nimble package).
- `examples/blog/` is the example site for readers: it uses every feature
  except `base_path`, islands and analytics (which change how a site is
  served or add scripts; `tests/fixtures/islands-site` has islands), and
  `tests/test_example_blog.nim` asserts each feature it uses in its build
  and runs `check` on it.
- `tests/test_quickstart_scenario.nim` runs the `README.md` quick-start
  commands in order from a clean directory outside the checkout, with a stub
  `wrangler` and a local bare git remote for the deployment step.
- `tests/macos_smoke.nim` (`just test-macos-smoke`, macOS only) compiles this
  checkout's CLI and verifies `new site`, `build`, `check`, and loopback
  `serve` with WebSocket live reload end to end.
- `scripts/check-doc-links.py`, `scripts/check-doc-provenance.py` and
  `scripts/check-llms-sync.py` (run by `just lint`) verify relative Markdown
  links and `#fragment` anchors, YAML front matter and `verifies:` provenance
  references on `docs/users/*.md` (and their absence on `README.md`,
  `AGENTS.md` and `docs/contributors/*.md`), and 100% synchronisation of
  `llms.txt` and `llms-full.txt` with `src/isonim_blog/cli.nim`.
- `examples/basic/` is the generic fixture site; `tests/fixtures/` holds a
  small theme and an islands site for the Nix checks and tests, the theme
  conformance fixture (`theme-conformance/`, content only) and a fixture theme
  exercising the format's expressive features (`theme-capabilities/`).
- `tests/theme_kit.nim` and `tests/theme_kit_browser.mjs` are the theme
  conformance kit (`just test-theme <theme>`); `tests/theme_kit_controls.nim`
  checks that the kit fails for broken themes (`just test-theme-controls`).
  Both browser checks serve built sites through `tests/pages_headers.mjs`,
  which applies the built `_headers` as Cloudflare Pages does;
  `tests/analytics_browser.nim` (also run by `just test-theme-controls`)
  checks an analytics beacon under the generated policy.

## Build graph

`repro.nim` builds the example site as separate edges: preparation reads only
layouts and includes, the compile reads the prepared program and library
sources, and the export reads the content. A content-only edit re-runs the
export and is a cache hit for the compile; a layout or include edit re-runs
preparation and the compile. Select it with `repro build example-basic`.
The export edge currently re-runs on every build: IsoNim publishes the output
directory with a raw `renameat2` system call that the Reprobuild monitor does
not yet observe, so the engine conservatively withholds that edge's cache
record. The prepare and export tools are built by the graph itself, so their
edges run them with `inlineExecCall` and depend on the producing compile.

## Dependencies

`config.nims` resolves `isonim` and `nim-everywhere` from real sibling checkouts
when they exist. Otherwise it uses the sources pinned in `flake.lock`, exported
by the dev shell as `ISONIM_BLOG_ISONIM_SRC` and
`ISONIM_BLOG_NIM_EVERYWHERE_SRC`. `ISONIM_BLOG_PINNED_SOURCES=1` selects only
those pinned sources even when siblings exist; the Nix package always sets it.
An absent selected dependency fails the compile.

The same config is used for direct Nim commands and the typed Reprobuild
graph. Build and test execution are separate graph edges. Use `just build` and
`just test`, which delegate to Reprobuild and capture logs under `test-logs/`.
The Nimble manifest supplies package metadata and dependency declarations;
it does not define workflow tasks. For direct compilation, name both output and
cache paths, for example:

```sh
nim c -r --out:build/tests/test_plumbing --nimcache:build/nimcache/direct-c tests/test_plumbing.nim
```

The Nimble manifest owns the version. No release is implied by a development
build reporting that version. `nix build` installs `bin/isonim-blog`,
`bin/isonim-blog-prepare` and the Apache-2.0 license, after running every test
suite inside the sandbox against locked inputs, with no sibling checkouts or
network access. `just nix-build` also builds the `example-basic`,
`example-blog`, `theme-minimal` and `build-site-*` checks; `nix build
.#checks.<system>.example-blog --rebuild` verifies a byte-identical rebuild.

## Hooks

The flake imports the shared `mcl-standard-hooks` set and adds `just lint` and
an always-running license-presence check. Its generated configuration is ignored
by Git. Enter the shell from this repository so installation targets it; if
Reprobuild hooks need repair, use `repro hooks ensure --vcs`.

## CI qualification

CI covers Linux x64/arm64 and macOS arm64 through the Nix environment. Windows
is not currently a supported development or package target. The native CLI
and backend-independent tests are both built; no browser tooling is needed.

Each platform resolves its runner through the shared chooser, which gives a
public repository GitHub-hosted runners whatever the Actions variable
`CI_RUNNER_MODE` says: `ubuntu-24.04` for Linux x64, `ubuntu-24.04-arm` for
Linux arm64, and `macos-15` for macOS arm64. The test and package gates run on
all three native platforms; pre-commit runs on Linux x64. Job and artifact
names use the platform.

Normal CI runs on `dev` and `stable` pushes and pull requests targeting those
branches. A reviewed bootstrap candidate can also be qualified by pushing its
exact commit to a temporary `ci/qualify-bootstrap-<identifier>` branch. This
explicit opt-in runs the same gates without a promotion. Retain the run URL and
tested SHA, and remove the temporary branch after qualification. No trigger
matches `agents` or `agents-to-dev-*` pushes.
