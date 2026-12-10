# isonim-blog

A static-blog framework built on [IsoNim](https://github.com/metacraft-labs/isonim):
Markdown posts and pages, layouts written as IsoNim components, themes as
packages, no JavaScript by default and byte-reproducible Nix builds.

A site is a directory of Markdown, data and layouts. `isonim-blog build`
turns it into static files: pages, tag, category and year archives, a
paginated post index, RSS and Atom feeds, a sitemap, JSON-LD, responsive
images and generated OpenGraph images. Maths and diagrams are rendered when
the site is built. The CLI also creates sites and posts, previews them with
live reload, checks links, feeds and front matter, and generates a
Cloudflare Pages deployment recipe.

## Quick start

You need [Nix](https://nixos.org/download/) with flakes enabled.

1. Build the CLI in a checkout of this repository.

The build runs the test suites first, which takes several minutes:

```sh
nix build                                   # the CLI, in ./result/bin
export PATH="$PWD/result/bin:$PATH"
```

2. Create a site, with the recipe for deploying it to Cloudflare Pages:

Create it outside the checkout, so that it becomes a repository of its own:

```sh
isonim-blog new site ~/my-blog --deploy cloudflare-pages
cd ~/my-blog
```

Replace the placeholder `url` in `site.toml` with the origin you deploy the
site at, such as `https://my-blog.pages.dev`, and add a post with
`isonim-blog new post "<title>"`.

3. Preview it at `http://127.0.0.1:4000/`; open pages reload on every edit:

```sh
isonim-blog serve --drafts
```

4. Check it, then build it into `public/`:

```sh
isonim-blog check
isonim-blog build
```

5. Deploy it from the site's dev shell, where the pinned `wrangler` is.

Commit the site with its `flake.lock`, add the git remote the recipe pushes
its publication tags to, create the Pages project and publish:

```sh
nix develop
git init -b main && git add -A && git commit -m "First version"
git remote add origin <your repository>
wrangler login
wrangler pages project create my-blog --production-branch main
just publish
```

`just deploy-preview` deploys a preview instead.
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
- [Markdown](docs/users/markdown.md): the Markdown dialect, tables, footnotes,
  figures, directives, maths and diagrams
- [Themes](docs/users/themes.md): naming, writing and checking a theme
- [Deploying to Cloudflare Pages](docs/users/deploying-to-cloudflare-pages.md)

`isonim-blog --help` lists every command and flag.

## Contributing

See the [development notes](docs/contributors/development.md) and the
[agent guide](AGENTS.md). Licensed under [Apache-2.0](LICENSE).
