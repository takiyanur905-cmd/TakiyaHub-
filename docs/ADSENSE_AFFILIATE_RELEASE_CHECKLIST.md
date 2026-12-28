# AdSense and Affiliate Income — Release Checklist

This is a preparation checklist, not a claim of approval or live monetization.

## Added in this draft
- Standalone public Bengali pages that do not alter the signed-out login-only Marketplace screen.
- About, Contact, Privacy, Terms, and Affiliate Disclosure pages.
- Three original Bengali educational guides and a guide index.
- Page titles, descriptions, canonical URLs, responsive shared CSS, robots.txt, and sitemap.xml.
- Accurate statements that PortPos checkout and seller digital-file upload are not currently enabled.
- No ad script, publisher ID, ad slot, affiliate tracking pixel, affiliate link, or paid service.

## Required before AdSense application
- Decide whether the root website should remain login-only. Public pages are directly crawlable, but the root URL still presents a login screen; this may materially reduce AdSense review readiness. Do not change that experience without a separate decision.
- Resolve the GitHub Pages project-path issue: the current public URL includes the repository path `/TakiyaHub-/`. Google says the site URL entered for AdSense must be a standard domain without a path. Before applying, choose a custom domain or a root-level hosting arrangement; do not assume the current project URL is directly eligible.
- The current repository-level robots.txt is prepared for a root-domain deployment. On a GitHub Pages project path, it is served below `/TakiyaHub-/` rather than at the host's origin root, so do not assume it is the domain-level robots.txt. Submit the sitemap through Search Console after selecting the final domain/hosting arrangement.
- Confirm the legal operator's public name and official contact email/address.
- Review Privacy Policy and Terms; fill actual retention, deletion, complaint, and jurisdiction details.
- Ensure public content is original, useful, accurate, and maintained; add more substantive articles based on genuine user needs.
- Test every public URL on mobile and desktop; check broken links and console errors.
- Create/verify the Google publisher account. Add the exact approved AdSense snippet only after the user provides or approves the publisher ID and separately approves the live change.
- Add ads.txt only with the exact publisher ID supplied by Google. Never fabricate a publisher ID.
- Complete required consent/privacy disclosures before personalized ads or tracking are enabled.

## Affiliate research snapshot
- A separate research note is in `docs/AFFILIATE_PROGRAM_RESEARCH_2026-12-28.md`.
- Star Tech and FabriSquad currently publish Bangladesh-specific affiliate details; Daraz advertises up to 18%, but its current payout details still need confirmation.
- These are candidates only. No application or agreement acceptance has taken place.

## Affiliate readiness
- Research only programs accepting Bangladesh-based publishers; verify payout method, threshold, and terms.
- The user must approve each program and submit their own application. Do not accept terms or submit applications on their behalf.
- Add only approved affiliate links, label them near recommendations, and link the disclosure page.
- Do not add tracking cookies or analytics until data flows are documented and approved.

## Separate release gates
- AdSense: legal/policy review, public-content review, site ownership, account eligibility, consent requirements, exact publisher snippet, ads.txt verification where applicable, and user approval.
- Affiliate: program eligibility and payout verification, user-accepted terms, approved links, disclosure placement, privacy review, and destination testing.
- Passing CI does not mean Google or an affiliate network has approved the site.
