# Cloudflare Pages Direct Upload preparation runbook — 29 December 2026

## Status

Internal preparation only. No Cloudflare account was accessed, connected or changed; no project or hostname was created or reserved; no files were uploaded; no public deployment or DNS change was made. The owner selected the project display name and preferred method, but this is not publication approval.

## Owner's recorded preference

- Project display name: **TakiyaHub Digital Marketplace**.
- Requested slug: `takiyahub-digital-marketplace`.
- Requested hostname: `https://takiyahub-digital-marketplace.pages.dev` (unverified and not reserved).
- Method: separate static Cloudflare Pages site using Direct Upload, without connecting GitHub.
- Marketplace remains separately hosted and login-only at its existing GitHub Pages path.

## Exact package boundary

The standalone source directory is `cloudflare-public-site/`. The validated package inventory is exactly these 16 files:

- `404.html`
- `DEPLOYMENT-README.md`
- `_headers`
- `about.html`
- `affiliate-disclosure.html`
- `contact.html`
- `guides/affiliate-basics.html`
- `guides/choose-ebook.html`
- `guides/digital-safety.html`
- `guides/index.html`
- `guides/sell-digital-work.html`
- `index.html`
- `privacy.html`
- `public.css`
- `robots.txt`
- `terms.html`

Do not upload the repository root or Marketplace app. The static package intentionally excludes app/authentication/Supabase/checkout code, secrets, ad code, publisher IDs, ads.txt, affiliate links, analytics and tracking.

## Recorded package evidence

- Package workflow: `.github/workflows/package-public-site.yml` validates source, enforces the exact 16-file inventory, creates a ZIP, tests ZIP integrity and uploads a temporary Actions artifact.
- Previously verified package workflow Run #113 passed all package steps on source commit `8a94fa3d569e983190c465776fd7f12876a87619`.
- Artifact name: `takiya-public-site`; size 32,472 bytes; SHA-256 `6322f1d19bb0b5981f6b27cf729555766bff94264189667ccda7d53b31e8454d`; stated expiry 5 January 2027.
- Run #113 validates that earlier package-source commit. It is not evidence of a Cloudflare upload or deployment, and documentation-only commits after that source commit do not refresh the artifact.

## Critical Direct Upload trade-off

Cloudflare Direct Upload is consistent with the owner's preference not to connect GitHub. However, a Direct Upload Pages project cannot later be converted to Git integration. If automatic Git-based deployment is wanted later, a separate Git-integrated Pages project would be needed. Do not choose Direct Upload casually or create a project until the owner confirms this trade-off.

## Pre-upload release gates

Do not upload the current package until all of the following are resolved:

1. B01/B03: legal operator and contracting-party wording privately verified and reviewed by qualified Bangladesh counsel.
2. B02/B04: public contact channels approved, controlled and monitored; off-login privacy/complaint workflow approved, staffed and tested.
3. B06–B10: provider, data-location, browser/network, retention and seller-document access facts verified sufficiently to make accurate public disclosures.
4. B11: Privacy and Terms revised from verified facts and approved; keep drafts unpublished until then.
5. B05: owner confirms the exact project name/slug and Direct Upload's permanent project-method trade-off; Cloudflare confirms hostname availability during creation.
6. B12: only after Cloudflare confirms the actual hostname, add exact canonical URLs and a matching sitemap; validate them against the actual target.
7. B13: obtain a separate explicit owner approval for project creation, file upload and public deployment.

## Authorized sequence after gates and approvals

1. Owner signs into Cloudflare independently and confirms the account and Free Pages option; do not request or store credentials.
2. Create the separate Pages project using the approved name/slug and Direct Upload. Confirm the actual assigned `pages.dev` hostname before editing SEO host references.
3. Build a fresh package from the exact approved PR commit after canonical/sitemap changes and successful CI; do not rely on an expired or stale artifact.
4. Upload only the 16-file standalone package, after rechecking the exact file list and archive integrity.
5. Record the Cloudflare deployment ID, assigned hostname and source commit privately in a release record; do not expose secrets.
6. Run the single planned live release test from blocker B14: every public URL, mobile/desktop rendering, internal/external links, robots/sitemap, signed-out access, Marketplace login-only boundary, console/network errors and crawler access.
7. Only after live release clearance, separately consider Search Console/AdSense eligibility. A `.pages.dev` site is only a candidate; signup acceptance and AdSense approval are not guaranteed.

## Current decision

**NOT READY TO UPLOAD OR PUBLISH.** This runbook removes ambiguity about the package and upload sequence, but it does not close legal, privacy, provider, hostname, approval or live-test blockers. No external action is authorized by this document.