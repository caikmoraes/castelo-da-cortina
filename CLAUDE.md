# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Static marketing/portfolio site for Castelo da Cortina (curtains, blinds and awnings business in Osasco-SP). Plain HTML/CSS/vanilla JS — no build step, no package manager, no framework, no CDN dependencies, no tests, no linter. All user-facing text is in Brazilian Portuguese.

The visual spec is the Claude Design canvas "Castelo da Cortina Redesign" (artboards Main, Cortinas, Persianas, Toldos, Contato, Mobile).

## Contact details (business rules)

- **WhatsApp: only (11) 99912-5703** (`https://wa.me/5511999125703`). It is the main call to action everywhere. Do not add a second WhatsApp number.
- Phone (11) 3605-9089 · castelodacortina@hotmail.com · R. Paraguaçú, 51 – Jardim D'Abril, Osasco/SP, CEP 06033-160.
- Opening hours are intentionally not shown until the owner provides them.
- Copy must not ask visitors to send photos (of the window, room, façade…); calls to action just invite them to talk on WhatsApp.
- Every WhatsApp button opens with a pre-filled message starting "Olá, vim pelo site e gostaria de…": the base one is "…fazer um orçamento.", model buttons name the model ("…orçamento de cortina romana."), the home "Agendar uma lavagem" button asks to schedule a cleaning, and the header button and mobile bar name the page's category on Cortinas/Persianas/Toldos. The JSON-LD `sameAs` keeps the plain `wa.me` link.

## Running locally

Serve over HTTP from the repo root (`file://` breaks the manifest `fetch`):

```sh
python -m http.server 8000   # then open http://localhost:8000
```

## Architecture

- `index.html` — home. `pages/{cortinas,persianas,toldos,contato}.html` — subpages, assets via `../`.
- Every page's `<body>` declares `data-page` (home|cortinas|persianas|toldos|contato) and `data-root` (`""` or `"../"`), and contains empty `#site-header` / `#site-footer` slots.
- `javascript/script.js` — single shared script, loaded at the end of `<body>`. It injects the header (plus the dark top strip on home only), the footer and the fixed mobile WhatsApp bar; sets `aria-current` from `data-page`; runs the mobile menu, the model picker and the lightbox. **Nav links, footer, the WhatsApp number and every WhatsApp message (`WA_MENSAGENS`) live here** — edit once, not per page.
- In-page WhatsApp buttons never hard-code `wa.me`: write `<a data-whatsapp="<key>" href="<root>pages/contato.html">` and add the key to `WA_MENSAGENS` (an unknown key falls back to `padrao`). The script swaps in the `wa.me` link with the message and opens it in a new tab; without JS the button leads to the Contato page. Exception: the WhatsApp card on the Contato page itself falls back to the plain `https://wa.me/5511999125703` (so a number change must update it too).
- `css/style.css` — single stylesheet; design tokens on `:root` (colours, fonts, spacing). Breakpoints: 1060px (menu collapses), 900px, 720px (phone layout + fixed WhatsApp bar).
- Fonts are self-hosted woff2 in `fonts/` (DM Serif Display for headings, Manrope variable for body; both OFL). Icons are inline SVG.

### Catalog pages (Cortinas / Persianas)

Each model is a static `<article class="model" id="<category>">` with its photo, copy and key points. The chips (`.chips`, hidden until JS runs) show one model at a time and keep the choice in the URL hash (`cortinas.html#romana`). Without JS every model is shown stacked.

### Galleries

- Any element with `data-gallery="img_<page>/<category>"` (+ `data-title`) opens a native `<dialog>` lightbox with every photo from `jsons/img_<page>/<category>/images.json`. `[data-count-for="…"]` is filled with the photo count.
- Manifest entries: `{ "url": "/img/…/x.webp", "sm": "/img/…/x-sm.webp", "w": …, "h": … }` (`sm` only when the original was wider than 640px). Featured `*CAR` photos come first.
- Photos are WebP only: `<name>.webp` (≤1600px wide) and `<name>-sm.webp` (≤640px). Originals were removed (recoverable from git history).

To add photos: drop JPEG/PNG files into `img/img_<page>/<category>/`, then

```sh
scripts/optimize-images.sh          # converts to WebP and deletes the originals (needs libvips)
python3 scripts/build_manifests.py  # regenerates every jsons/**/images.json
```

To add a category: create the image folder, run both scripts, and add the model's `<article>` and chip to the page.

### Known quirks

- Production is https://www.castelodacortina.com.br (behind Cloudflare); the GitHub Pages URL is only for testing. Every push to `master` (and "Run workflow") runs `.github/workflows/deploy.yml`, which calls `scripts/deploy.sh` to publish that commit over plain FTP (lftp; the host offers no SFTP/FTPS for the deploy account) to the server's site folder (`castelo-da-cortina/`) and tags the commit with a semver version `vX.Y.Z` computed by `scripts/next-version.sh` from the commit messages since the last version (`type!:`/`BREAKING CHANGE:` → major, `feat:` → minor, else patch; first is v1.0.0; a commit that already has a version or is older than the latest gets none; `scripts/test-next-version.sh` tests it). Re-running an earlier run is the rollback. There is no HTTP check of the live site after publishing: Cloudflare answers 403 to GitHub's runners, so it was dropped. Credentials live only in the `production` environment (master only); never write the server name, user or password in the repo. `scripts/deploy.sh` is also the manual fallback (no tag); `scripts/test-deploy.sh` tests it locally. The README "Publicação (deploy)" section documents it all.
- Only the site files are published, and deletions happen only inside the six site folders, never at the top of the server's `castelo-da-cortina/` folder. The site-files list (`index.html robots.txt sitemap.xml css fonts img javascript jsons pages`) lives in `scripts/deploy.sh` and in the README: a new top-level site file or folder must be added to both, or it is not published.
- SEO: every page has a `<link rel="canonical">` to its production URL, `index.html` carries the `LocalBusiness` JSON-LD, and `sitemap.xml` / `robots.txt` list the pages. A new page needs its canonical and a sitemap entry; contact changes must also update the JSON-LD.
