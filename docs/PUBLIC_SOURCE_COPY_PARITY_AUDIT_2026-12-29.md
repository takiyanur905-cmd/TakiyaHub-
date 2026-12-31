# Public source-copy parity audit — 29 December 2026

## Purpose and scope

Read-only comparison of the repository-root public information pages and the Cloudflare standalone package at the exact source revision `051a6e0cd4ef0f8e2c684d3484c3d79210c5951f`. This audit does not test a deployed site, establish which copy is served in production, or authorize replacing either copy.

## Results

The following pairs were compared as HTML source:

| Page | Root file | Standalone package | Result |
|---|---|---|---|
| Privacy | `privacy.html` | `cloudflare-public-site/privacy.html` | Not byte-identical; same nine main section headings |
| Terms | `terms.html` | `cloudflare-public-site/terms.html` | Not byte-identical; same ten main section headings |
| Affiliate disclosure | `affiliate-disclosure.html` | `cloudflare-public-site/affiliate-disclosure.html` | Not byte-identical; same six main section headings |
| Contact | `contact.html` | `cloudflare-public-site/contact.html` | Not byte-identical; same five main section headings |

The differences are not only formatting. The standalone copies use more explicit language that the legal operator identity has not been verified against the current Trade License/government record. Their footers also state that new checkout/order creation, payment gateway, new seller file upload and buyer download/transfer are currently disabled, including the source flag `DIGITAL_FILE_TRANSFER_ENABLED = false`. The root copies retain shorter/older footer language and do not state all of those feature limitations in the same way. The root Privacy and Terms introductions also use earlier, less explicit brand/legal-identity wording.

## Release implication

- Treat `cloudflare-public-site/` as the candidate standalone public package for the AdSense/affiliate preparation work, subject to the still-unresolved deployment and legal gates.
- Do not assume repository-root pages and Cloudflare package pages are interchangeable or synchronized.
- Do not copy one version over the other until the intended serving path for each file is confirmed and the application routing/deployment impact is understood.
- Before merge or publication, the owner/reviewer must decide which copy is authoritative and either deliberately synchronize the appropriate public text or document why the two copies intentionally differ.
- No legal identity, support monitoring, privacy retention, processor inventory, governing law, or complaint route is verified by this source comparison.

## Verification limits

This was a source-level comparison of the four pairs listed above. It did not inspect all duplicated guides, scripts, CSS, robots files or deployment configuration for semantic parity. It did not perform a browser, network, crawler, DNS or production check. No CI pass is claimed for this audit.

## Release status

PR #159 remains Draft, open and unmerged. This audit is a documentation finding only and does not authorize deployment, PR merge, legal publication, AdSense application or affiliate activation.


## About-page follow-up — exact PR head 133fe1f829ed27b3edd6b56abb275e7c059492f4

A read-only comparison was also made for `about.html` and `cloudflare-public-site/about.html`, which were outside the original four-pair scope above. Their main article content is text-identical at this revision, including the public brand, owner-reported Trade License name/sole-proprietorship description, counsel-pending caveat, operating-method description and payment/upload limitation statement. The HTML is not byte-identical: the standalone page has its own main-content anchor, navigation/relative paths, Marketplace login destination and more explicit footer feature-state wording (including buyer download/transfer disabled). This is an intentional serving-context difference, not evidence that the pages are interchangeable.

The same exact-head spot check of Privacy and Terms confirms that their root and standalone main-content wording is not fully identical. In particular, introductory legal-identity wording differs; both copies retain the owner-reported status and counsel-pending limitation, and both Privacy copies reference the Personal Data Protection Act, 2026. Treat these as separate draft copies and obtain owner/counsel direction on which route is authoritative before publication. Do not synchronize by blind overwrite.

This follow-up is source-only; it does not establish which pages are served in Production, verify a live deployment, or grant publication/merge approval.


## Full public-package follow-up — exact PR head 14ff94f5ae41646915016593ab765394dc15fca5

A further read-only source pass was completed at the exact PR branch head above.

### Brand and contact consistency
- The root and Cloudflare copies of About, Contact, Privacy and Terms contain the selected public brand **TakiyaHub Digital Marketplace** and the owner-reported Trade License name **“সরকার এন্টার প্রাইজ”**; the previous wording **“TakiyaHub Digital Solutions”** was not found in those eight inspected files.
- Both Contact copies and the inspected Privacy/Terms copies show the same support email and phone number.
- These are source observations only. The Trade License details remain owner-reported, not independently verified by the maintainer; exact contracting-party wording remains subject to Bangladesh counsel review.

### Navigation, crawler and package observations
- Both root and standalone guide indexes point to four guide pages whose matching files exist in their respective source directories. The standalone package also contains its own 404 page, `_headers`, `robots.txt` and deployment instructions.
- Root `robots.txt` points to the repository GitHub Pages sitemap. The root sitemap lists the public information pages and four guide pages; the referenced source files were present in the branch.
- The Cloudflare package intentionally has no canonical URLs or sitemap yet. Its `robots.txt` says to add a Sitemap directive only after the final public hostname and sitemap URL are confirmed. This is consistent with the deployment instructions; do not invent or publish a canonical hostname before Cloudflare confirms it.
- Root and standalone Privacy/Terms copies remain non-identical in wording and serving context. The standalone copies include explicit disabled checkout/payment/upload/download limitations; root copies do not express every footer limitation in the same way. Do not blindly overwrite one copy with the other.
- Source-file presence and relative-link spot checks are not a full automated crawl, browser test, HTTP response test, DNS check or production verification.

### Exact-head CI result
All four PR workflows for exact head `14ff94f5ae41646915016593ab765394dc15fca5` completed successfully:
- TakiyaHub Quality Checks — run `52480770014`; all 10 jobs succeeded, including `product-storage-api-integration`.
- Package Cloudflare Public Site — run `52480770022`.
- Public Monetization Content Checks — run `52480770023`.
- Combined delivery and refund draft runtime gate — run `52480770028`.

These results establish source/CI/package validation at this exact commit only. They do not establish production deployment, legal approval, Google AdSense or affiliate acceptance, live payment/download readiness, or revenue.

### Release status
PR #159 remains Open, Draft and unmerged. No Cloudflare project creation, deployment, DNS change, external account connection, Production configuration change, monetization activation, payment enablement or buyer-download activation was performed. Privacy/Terms remain drafts pending provider/data-flow evidence and qualified Bangladesh legal review.
