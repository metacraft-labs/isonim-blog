# isonim-blog

A static-blog framework built on [IsoNim](https://github.com/metacraft-labs/isonim):
Markdown posts and pages, layouts written as IsoNim components, themes as
packages, no JavaScript by default and byte-reproducible Nix builds.

A site is a directory of Markdown, data and layouts. `isonim-blog build`
turns it into static files: pages, tag, category and year archives, a
paginated post index, RSS and Atom feeds, a sitemap, JSON-LD, responsive
images and generated OpenGraph images. Build-time syntax highlighting, maths
and diagrams run when the site is built, with zero client JavaScript. The CLI
also creates sites and posts, previews them with live reload, checks links,
feeds and front matter, and generates a Cloudflare Pages deployment recipe.

The Markdown dialect covers CommonMark prose (`*italic*`, `**bold**`, nested
lists, reference-style links, thematic breaks, Setext headings) plus GFM
tables, task lists, strikethrough, footnotes, figures, and directives, while
keeping raw HTML tags strictly escaped. See
[Markdown](docs/users/markdown.md) for the exact dialect.

## Quick start

You need [Nix](https://nixos.org/download/) with flakes enabled.

1. Build the CLI in a checkout of this repository.

The build runs the test suites first, which takes several minutes:

```sh
nix build                                   # the CLI, in ./result/bin
export PATH="$PWD/result/bin:$PATH"
```

2. Create a site outside the checkout with the Cloudflare Pages recipe:

```sh
isonim-blog new site ~/my-blog --deploy cloudflare-pages
cd ~/my-blog
```

Replace the placeholder `url` in `site.toml` with the origin you deploy the
site at, such as `https://my-blog.pages.dev`, and create your first post:

```sh
isonim-blog new post "First notes"
```

3. Preview the site at `http://127.0.0.1:4000/` with live reload on edit:

```sh
isonim-blog serve --drafts
```

4. Check links, anchors, front matter, alt text and feeds, then build `public/`:

```sh
isonim-blog check
isonim-blog build
```

5. Prepare the repository and deploy from the site's pinned dev shell:

Commit the site with its `flake.lock` and add the git remote that `just publish`
pushes its publication tags to:

```sh
nix develop
git init -b main && git add -A && git commit -m "First version"
git remote add origin <your repository>
```

The remaining steps connect to your live Cloudflare account (external human
steps requiring Cloudflare credentials): authenticate `wrangler`, create the
Pages project once, and publish production:

```sh
wrangler login
wrangler pages project create my-blog --production-branch main
just publish
```

Run `just deploy-preview` from a non-production branch to deploy a preview
instead.
[Deploying to Cloudflare Pages](docs/users/deploying-to-cloudflare-pages.md)
describes the recipe, the credentials it needs and the preview workflow.

The example site [`examples/blog/`](examples/blog) uses every feature of a
site served at the root of its host without scripts: all but `base_path`,
islands and analytics. Build it from its directory with `isonim-blog build`.

## Documentation

- [Writing and previewing](docs/users/writing-and-previewing.md): `new`,
  `publish-draft`, `serve` and `check`
- [Building a site](docs/users/building-a-site.md): the directory layout,
  layouts, archives, feeds, images, OpenGraph images, zero JavaScript, `build`
  and Nix builds
- [Configuration](docs/users/configuration.md): `site.toml`, front matter and
  permalinks
- [Markdown](docs/users/markdown.md): the Markdown dialect, syntax
  highlighting, tables, footnotes, figures, directives, maths and diagrams
- [Themes](docs/users/themes.md): naming, writing and checking a theme
- [Deploying to Cloudflare Pages](docs/users/deploying-to-cloudflare-pages.md)

Machine-readable documentation for AI coding agents:

- [llms.txt](llms.txt): compact agent entry point and CLI cheatsheet
- [llms-full.txt](llms-full.txt): complete single-file technical reference

`isonim-blog --help` lists every command and flag.

## Contributing

See the [development notes](docs/contributors/development.md) and the
[agent guide](AGENTS.md). Licenced under [Apache-2.0](LICENSE).
