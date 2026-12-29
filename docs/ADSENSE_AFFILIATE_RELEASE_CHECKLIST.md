# AdSense and Affiliate Income — Release Checklist

This is a preparation checklist, not a claim of approval or live monetization.

## Added in this draft
- Standalone public Bengali pages that do not alter the signed-out login-only Marketplace screen.
- About, Contact, Privacy, Terms, and Affiliate Disclosure pages.
- Four original Bengali educational guides (including affiliate transparency) and a guide index.
- Page titles, descriptions, canonical URLs, responsive shared CSS, robots.txt, and sitemap.xml.
- Accurate statements that new checkout/order creation and the payment gateway are disabled, new seller digital-file upload is disabled, and buyer download/transfer is fail-closed in the current Marketplace frontend source (`DIGITAL_FILE_TRANSFER_ENABLED = false`). Do not describe existing paid-order downloads as available.
- No ad script, publisher ID, ad slot, affiliate tracking pixel, affiliate link, or paid service.
- Added a separate static-site package under `cloudflare-public-site/`: public hub as `index.html`, About, Contact, Privacy, Terms, Affiliate Disclosure, four Bengali guides, a 404 page, root robots.txt, and Cloudflare `_headers`.
- Added `cloudflare-public-site/DEPLOYMENT-README.md` with no-build Cloudflare Pages settings. The folder excludes the Marketplace app, Supabase client, authentication, checkout, secrets, ad code, publisher IDs, ads.txt, affiliate links, analytics, and tracking.
- Footer links return to the existing Marketplace login URL; public-site home/navigation stays within the separate static site. The login-only Marketplace source files are untouched.
- The package intentionally has no canonical URLs or sitemap until a final public hostname is confirmed; deployment instructions require adding both after hostname selection.
- Extended `scripts/check-public-content-pages.js` to verify the separate package pages, Bengali metadata, no unexpected scripts/canonical placeholders, internal links, Marketplace link, inactive-feature notices, Cloudflare headers, robots.txt and deployment notes.

## Required before AdSense application
- Decide whether the root website should remain login-only. Public pages are directly crawlable, but the root URL still presents a login screen; this may materially reduce AdSense review readiness. Do not change that experience without a separate decision.
- Resolve the GitHub Pages project-path issue: the current public URL includes the repository path `/TakiyaHub-/`. Google's standard AdSense signup requires a standard domain URL without a path, query, fragment, or port. Before applying, choose a custom domain or another eligible root-level hosting arrangement; do not assume the current project URL is directly eligible.
- A no-domain hosting candidate has now been identified for evaluation: Cloudflare Pages provides a project root at `<project>.pages.dev`; the official Public Suffix List currently includes `pages.dev` and `github.io`. Google's AdSense Sites-management guidance says domains and subdomains on the Public Suffix List can be added as sites. Google also allows a new AdSense account to be created without a site URL and the site added later. However, Google's separate initial-signup URL guidance says non-partner subdomains are not accepted in that signup field. Therefore, do not enter a `.pages.dev` URL in the initial signup field or assume acceptance; if the owner later chooses this no-cost route, create the account without a site URL and check whether the AdSense Sites page accepts the deployed `.pages.dev` site. This is an eligibility path to test, not a guarantee of review or approval.
- To preserve the Marketplace's login-only entry screen, any Cloudflare Pages evaluation must publish a separate public-content root (with its own public `index.html`) rather than deploy the full application root. The public root must be reachable without a password, expose the HTML needed for ownership verification, and permit AdSense crawler access. Cloudflare Pages offers a free static-hosting tier, but creating/linking a Cloudflare account and deploying a new public site are external account/deployment actions and require separate owner approval. No account was connected and no deployment was made.
- The current repository-level robots.txt is prepared for a root-domain deployment. On a GitHub Pages project path, it is served below `/TakiyaHub-/` rather than at the host's origin root, so do not assume it is the domain-level robots.txt. Submit the sitemap through Search Console after selecting the final domain/hosting arrangement.
- Keep the public brand **TakiyaHub Digital Marketplace** distinct from the Trade License business name **“সরকার এন্টার প্রাইজ”** (sole proprietorship). The owner reports that the current Trade License QR-code and online verification showed the details as correct and valid; this is owner-reported evidence, not independent verification by the maintainer. Qualified Bangladesh counsel must still confirm the exact contracting-party wording and required public disclosures. Use only the existing contact details the owner has approved. Do not publish a physical address until it is checked against the current Trade License and explicitly approved for public display.
- Review Privacy Policy and Terms; fill actual retention, deletion, complaint, and jurisdiction details.
- Public-copy identity follow-up: the root and Cloudflare About, Terms and Privacy drafts distinguish the public brand **TakiyaHub Digital Marketplace** from the owner-reported Trade License business name **“সরকার এন্টার প্রাইজ”** and retain a counsel-pending notice. Do not describe the business name as independently verified by the maintainer. Privacy/Terms remain drafts until qualified Bangladesh counsel reviews the contracting-party wording and the owner/provider evidence needed for data, retention and legal disclosures is complete.
- Ensure public content is original, useful, accurate, and maintained; add more substantive articles based on genuine user needs.
- Test every public URL on mobile and desktop; check broken links and console errors.
- Create/verify the Google publisher account. Add the exact approved AdSense snippet only after the user provides or approves the publisher ID and separately approves the live change.
- Add ads.txt only with the exact publisher ID supplied by Google. Never fabricate a publisher ID.
- Complete required consent/privacy disclosures before personalized ads or tracking are enabled.

## Affiliate research snapshot
- Current official program research is documented in `docs/AFFILIATE_PROGRAM_RESEARCH_2026-12-28.md`.
- Star Tech: 7-day last-click attribution, ৳1,000 withdrawal minimum, cash withdrawal by hotline under current published terms, and possible closure after 3 months without sales.
- FabriSquad: advertised 5%–10%, 365-day rolling referral validity, bank/bKash payout usually within 7 working days after request/review; commissions exclude returned, partially delivered, or exchanged orders.
- Daraz: the current official Bangladesh FAQ advertises up to 12% (not 18%); the agreement specifies 7-day last-click cookie attribution, ৳2,500 invoice threshold, and payment within 15 days after invoice issuance, subject to exclusions and deductions. Actual commission rates are specified in writing and may change.
- These are candidates only. No application or agreement acceptance has taken place.

## Affiliate readiness
- Research only programs accepting Bangladesh-based publishers; verify current payout method, threshold, and terms before application.
- The user must approve each program and submit their own application. Do not accept terms or submit applications on their behalf.
- Add only approved affiliate links, label them near recommendations, and link the disclosure page.
- Do not add tracking cookies or analytics until data flows are documented and approved. Daraz's agreement describes a 7-day cookie and device-ID tracking, and prohibits cookie stuffing, auto-redirects, and unsolicited cookie placement; reflect the actual third-party tracking and consent requirements in the Privacy Policy before activating any Daraz link.

## Separate release gates
- AdSense: legal/policy review, public-content review, site ownership, standard-domain URL, account eligibility, consent requirements, exact publisher snippet, ads.txt verification where applicable, and user approval.
- Affiliate: program eligibility and payout verification, user-accepted terms, approved links, disclosure placement, privacy review, and destination testing.
- Passing CI does not mean Google or an affiliate network has approved the site.

## Official Google requirements checked on 29 December 2026
The following official Google Help pages were reviewed while refining this checklist:

- [AdSense eligibility requirements](https://support.google.com/adsense/answer/9724): applicants need their own original, high-quality content that complies with policy; applicants must be at least 18, or a parent/guardian must apply using their own account.
- [Entering the site URL](https://support.google.com/adsense/answer/2784438): a standard signup URL must not contain a path, query, fragment, or port. Google also limits non-partner subdomains, so the current GitHub Pages project URL is not a suitable standard signup URL as-is.
- [Preparing pages for AdSense](https://support.google.com/adsense/answer/7299563): Google emphasizes unique and useful content, clear navigation, and a good user experience. A login-only root page is not a substitute for accessible content pages.
- [Site ownership](https://support.google.com/adsense/answer/91205): the publisher must control the site's HTML so the verification/AdSense code can be placed in the page.
- [Publisher privacy disclosures](https://support.google.com/adsense/answer/10502938): the privacy policy must explain relevant data collection, sharing and use, including cookies, web beacons, IP addresses or other identifiers and third-party ad-serving technologies.
- [Site review and activation](https://support.google.com/adsense/answer/7584263): Google reviews the whole site; approval is not guaranteed, and ads cannot be shown until the site is approved.
- [AdSense program policies](https://support.google.com/adsense/answer/48182): ads must not be placed on non-content pages or implemented in ways that mislead users or interfere with navigation.
- [Complete AdSense account setup](https://support.google.com/adsense/answer/7402256): Google's current setup guidance says that, starting June 2026, identity verification may be required before ads can be shown and payments received. If requested, a current government-issued photo ID is needed; a video selfie may also be requested depending on location. Google gives 45 days from the first request to complete verification before activation is paused. Keep the AdSense payments-profile name and details accurate and consistent with official documents. Do not upload identity documents in this repository or share them in chat.

Operational consequence: do not place ads on the signed-out login screen or private account screens. Keep ads, if approved later, only on suitable public content pages and only after privacy disclosures, consent requirements, account approval, and the user's separate deployment approval are satisfied. This is a preparation note, not legal advice or an approval guarantee.

## Public-site and legal readiness audit
- Detailed source-level findings and owner decisions are recorded in [PUBLIC_SITE_LEGAL_READINESS_AUDIT_2026-12-28.md](PUBLIC_SITE_LEGAL_READINESS_AUDIT_2026-12-28.md).
- Audit conclusion: public content structure is present, but Privacy Policy and Terms remain drafts. Do not finalize by guessing data-retention periods, deletion procedures, legal operator identity, public address, governing law, or complaint route.
- Verify the actual deployed data processors, cookies/identifiers, logs, cross-border processing and retention against production configuration before updating the Privacy Policy.
- Verify the legal operator and applicable Bangladesh consumer/privacy obligations with a qualified local legal professional before final publication.
- Repository checks are source-level checks only; they do not establish live-site rendering, indexing, performance, or browser-console health.

- The audit now includes a source-evidenced data-flow matrix for Supabase Auth, profile data, seller identity documents, marketplace/financial records, browser sessionStorage, jsDelivr and the account-deletion worker. It confirms that seller verification documents are currently described in SQL as retained privately for legal review after account anonymization; the retention period is not defined in the inspected source.
- Do not describe account deletion as immediate complete erasure. Verify the document-retention basis and period, live Auth/provider settings, backup/log lifecycle and deployed browser storage/network behavior before finalizing disclosures.
