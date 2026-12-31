# Public-site SEO, crawler and AdSense source audit — 29 December 2026

## Review scope and limits

- Repository: `takiyanur905-cmd/TakiyaHub-`
- Review branch: `feat/adsense-affiliate-public-site-release`
- Exact source snapshot reviewed: PR #159 HEAD `713a016c7243f0a32d1813f16ece761f1afaf4b5`.
- Scope: read-only source review of the separate `cloudflare-public-site/` package, its `robots.txt`, deployment instructions, the public-content validation script, and the AdSense readiness checklist.
- No live website, DNS, Cloudflare account, Search Console, AdSense account, browser network trace, or crawler was accessed. No indexing, performance, ownership, or AdSense approval is claimed.

## Page metadata inventory

The 11 intended indexable content pages were checked individually:
- `index.html`, `about.html`, `contact.html`, `privacy.html`, `terms.html`, `affiliate-disclosure.html`
- `guides/index.html`, `guides/digital-safety.html`, `guides/choose-ebook.html`, `guides/sell-digital-work.html`, `guides/affiliate-basics.html`

All 11 have:
- Bengali document language (`lang="bn"`);
- a page-specific HTML title;
- a meta description;
- `meta name="robots" content="index,follow"`;
- a primary H1;
- no inline or external script tags in the static page source.

The 404 page has a title and H1, but the inspected source does not include a meta description or an explicit `noindex` directive. Add `noindex,follow` and a concise description before deployment so the not-found document is not treated as an ordinary search result.

The 11 content pages currently have no canonical link, Open Graph/social preview metadata, or structured-data markup. Canonical URLs are intentionally withheld until the final public hostname is selected; do not invent them. Open Graph tags and appropriate structured data can be considered after the real hostname and page identity are fixed. Structured data is optional and must not be fabricated.

## Crawler and sitemap findings

- `cloudflare-public-site/robots.txt` contains `User-agent: *` and `Allow: /`, so the authored rules do not block public crawling.
- It deliberately has no Sitemap directive because the final public hostname and sitemap URL are not confirmed.
- `cloudflare-public-site/sitemap.xml` is absent. This is an intentional deployment gate, not a verified sitemap success.
- The repository-root GitHub Pages copy has its own project-path canonical/sitemap configuration. It must not be copied blindly into the separate Cloudflare site: those URLs would point to the wrong host/path if the Cloudflare package is deployed elsewhere.
- After the owner chooses and verifies the final hostname, generate a sitemap containing only canonical, public, indexable URLs; add the matching Sitemap directive to the deployed origin-root robots.txt; verify both return successfully and that every sitemap URL resolves to the intended canonical page.
- The public pages are static HTML and do not depend on JavaScript to reveal their main text in the inspected source. This is a positive crawlability characteristic, not proof that a search engine has fetched or indexed them.

## Existing validator coverage and gaps

`scripts/check-public-content-pages.js` validates the repository-root page titles/descriptions/canonical tags/robots directives, root sitemap URL inventory, local references, Marketplace login boundary and inactive feature notices. For the separate Cloudflare package it validates page presence, Bengali language, title, absence of scripts, skip navigation, main landmark, inactive-feature footer, local references, 404 presence, headers, robots file, deployment notes and accessibility CSS hooks.

During this audit, the validator was strengthened to require a useful meta description on every Cloudflare HTML page and an explicit robots directive: `index,follow` on the 11 content pages and `noindex,follow` on the 404 page. The validator still does not verify unique titles/descriptions, canonical URLs after a hostname is chosen, sitemap XML for the Cloudflare package, or deployed HTTP status/content-type/redirect behavior. It also does not establish actual crawler access, page speed, mobile rendering, or indexing.

## AdSense technical boundary

- No AdSense script, publisher ID, ad slot, `ads.txt`, analytics, affiliate URL, or tracking pixel was found in the inspected static public package.
- This is correct for the current preparation stage: no ads should be placed on the Marketplace login screen or private account pages.
- Public content exists in a separate static package, but it is not deployed and the final hostname is not selected. The existing GitHub Pages project URL includes a repository path and is not the intended final public-site host for the separate package.
- Privacy and Terms remain drafts. Processor inventory, email provider, browser identifiers, retention/deletion, privacy-request route, legal operator, governing law and complaint escalation remain unresolved in the prior legal audit.
- Original useful content and clear navigation are present in source, but this audit does not judge Google's full-site quality review and cannot guarantee AdSense eligibility or approval.

## Required next actions

1. Completed in this source update: added `noindex,follow` and a concise meta description to `cloudflare-public-site/404.html`, and added validator checks for descriptions and robots directives across all 12 Cloudflare HTML documents.
2. Choose and verify the final public hostname before adding canonical URLs, Open Graph URLs/images, sitemap entries or the robots Sitemap directive.
3. Extend the validator to require descriptions and explicit robots behavior on all 12 Cloudflare HTML documents, verify unique titles/descriptions, and validate sitemap/canonical consistency once the hostname is known.
4. After separately approved deployment, test origin-root `/robots.txt`, `/sitemap.xml`, every public URL, expected 404 HTTP status, redirects, canonical tags, mobile/desktop rendering and Search Console crawl reports.
5. Complete owner/provider evidence and qualified Bangladesh legal review before finalizing Privacy/Terms or submitting AdSense.
6. Only after separate owner approval, configure AdSense ownership verification and any ads.txt entry using the exact publisher information supplied by Google.

## Disposition

**Source preparation: partially ready. Public deployment, crawler verification, AdSense application and monetization activation: not ready.** The 11 content pages have basic indexable metadata and are not script-dependent in source. Final hostname, canonical URLs, Cloudflare sitemap, 404 noindex, live HTTP/crawler verification, policy/legal evidence and owner approval remain outstanding. PR #159 remains Draft and unmerged; no external account or deployment action is authorized by this audit.
