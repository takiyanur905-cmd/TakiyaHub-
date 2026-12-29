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
