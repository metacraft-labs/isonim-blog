set shell := ["bash", "-euo", "pipefail", "-c"]

# `just build` and `just test` are `repro build` and `repro test`, which lease
# each action of the graph themselves. The other heavy commands take a lease
# from the host's RunQuota budget through `{{rq}}` (runquota.just), so several
# checkouts, agent sessions or CI jobs on one host share one budget; where
# RunQuota is not installed it is empty. `just test-runquota-bridge` checks
# that each of them takes one.
import 'runquota.just'

# The Nix system of this host (`x86_64-linux`, `aarch64-darwin`, ...).
nix_system := arch() + "-" + if os() == "macos" { "darwin" } else { os() }

default:
    @just --list

build:
    @mkdir -p test-logs
    repro build 2>&1 | tee test-logs/build.log

test:
    @mkdir -p test-logs
    repro test 2>&1 | tee test-logs/test.log

# Keep this separate from prek: the pre-commit lint hook calls this recipe.
lint:
    @mkdir -p test-logs
    just lint-checks 2>&1 | tee test-logs/lint.log

lint-checks:
    bash scripts/check-license.sh
    python3 scripts/check-doc-links.py
    python3 scripts/check-doc-links.py --self-test
    python3 scripts/check-doc-provenance.py
    python3 scripts/check-doc-provenance.py --self-test
    python3 scripts/check-llms-sync.py
    python3 scripts/check-llms-sync.py --self-test
    {{rq}} nim check src/isonim_blog_cli.nim
    {{rq}} nim check src/isonim_blog_prepare.nim
    for suite in tests/test_*.nim; do {{rq}} nim check "$suite"; done
    {{rq}} nim check tests/theme_kit.nim
    {{rq}} nim check tests/theme_kit_controls.nim
    {{rq}} nim check tests/analytics_browser.nim
    {{rq}} nim check tests/macos_smoke.nim
    node --check tests/theme_kit_browser.mjs
    node --check tests/pages_headers.mjs
    node --check tests/analytics_browser.mjs
    nixfmt --check flake.nix nix/site.nix
    shellcheck scripts/*.sh
    shfmt -d scripts/*.sh
    actionlint

pre-commit:
    @mkdir -p test-logs
    prek run --all-files 2>&1 | tee test-logs/pre-commit.log

fmt:
    nimpretty src/*.nim src/isonim_blog/*.nim tests/*.nim
    nixfmt flake.nix nix/site.nix
    shfmt -w scripts/*.sh

# The package (with every suite in the sandbox) and the site-builder checks,
# then the check that a refused source time says why.
nix-build: && source-time-refusal
    @mkdir -p test-logs
    system={{nix_system}}; \
    {{rq}} nix build --print-build-logs .#default \
        ".#checks.$system.example-basic" \
        ".#checks.$system.example-blog" \
        ".#checks.$system.theme-minimal" \
        ".#checks.$system.build-site-contract" \
        ".#checks.$system.build-site-clock" \
        ".#checks.$system.build-site-source-clock" \
        ".#checks.$system.build-site-islands" 2>&1 | tee test-logs/nix-build.log

# build-site-source-clock proves an unknown source time is refused; this
# proves the refusal says why (the message is not visible to tryEval). An
# evaluation that builds nothing, so it takes no lease.
source-time-refusal:
    system={{nix_system}}; \
    if message="$(nix eval --impure --raw --expr "(((builtins.getFlake (toString ./.)).lib.$system.buildSite { src = { outPath = ./examples/basic; lastModified = 0; }; }).drvPath)" 2>&1)"; then \
        echo "buildSite accepted lastModified = 0" >&2; exit 1; \
    fi; \
    grep -qF 'src carries no source time (lastModified is 0)' <<<"$message" || { echo "$message" >&2; exit 1; }

# The theme conformance kit: check a theme directory (the shipped
# themes/minimal, a theme package, or a private site-local theme) against
# the generic fixture, including axe-core in Chromium in both colour schemes.
test-theme theme:
    @mkdir -p test-logs build/bin
    {{rq}} nim c --hints:off -d:release --out:build/bin/theme-kit --nimcache:build/nimcache/theme-kit tests/theme_kit.nim
    theme={{ quote(theme) }}; case "$theme" in /*) ;; *) theme={{ quote(invocation_directory()) }}/"$theme" ;; esac; \
        {{rq}} build/bin/theme-kit "$theme" 2>&1 | tee test-logs/test-theme.log

# The kit's browser checks must fail for broken themes: low contrast in
# either scheme, sideways scrolling at 360px, a scroll box the keyboard
# cannot reach, a script, a missing layout. Also checks that the minimal
# theme scrolls long code and wide tables by default and wraps code on request.
# Then checks, in the same browser, that an analytics beacon on another origin
# works under the generated policy with connect_origins and is blocked
# without it.
test-theme-controls:
    @mkdir -p test-logs build/bin
    {{rq}} nim c --hints:off -d:release --out:build/bin/theme-kit --nimcache:build/nimcache/theme-kit tests/theme_kit.nim
    {{rq}} nim c -r --hints:off --out:build/bin/theme-kit-controls --nimcache:build/nimcache/theme-kit-controls tests/theme_kit_controls.nim 2>&1 | tee test-logs/test-theme-controls.log
    {{rq}} nim c -r --hints:off --out:build/bin/analytics-browser --nimcache:build/nimcache/analytics-browser tests/analytics_browser.nim 2>&1 | tee test-logs/analytics-browser.log

# End-to-end macOS smoke test: `new site`, `build`, `check`, and loopback
# `serve` with WebSocket live reload using this checkout's compiled CLI.
test-macos-smoke:
    @if [ "{{os()}}" != "macos" ]; then echo "test-macos-smoke requires macOS (current OS: {{os()}})" >&2; exit 1; fi
    @mkdir -p test-logs build/bin
    {{rq}} nim c -r --hints:off --out:build/bin/macos-smoke --nimcache:build/nimcache/macos-smoke tests/macos_smoke.nim 2>&1 | tee test-logs/test-macos-smoke.log

# Every heavy recipe above takes a RunQuota lease, and the check fails when the
# prefix is removed (tests/test_runquota_bridge.sh; needs `runquota` and
# `runquotad` on PATH).
test-runquota-bridge:
    bash tests/test_runquota_bridge.sh --require
    bash tests/test_runquota_bridge.sh --require --mutate-drop-bridge

alias t := test
