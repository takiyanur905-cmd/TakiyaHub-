# Public policy content accuracy audit — 29 December 2026

## Scope and limits

Reviewed the current PR branch copies:
- `cloudflare-public-site/privacy.html`
- `cloudflare-public-site/terms.html`
- `cloudflare-public-site/affiliate-disclosure.html`

Compared their wording against the source-only data-flow inventory in `docs/PRIVACY_DATA_FLOW_SOURCE_AUDIT_2026-12-29.md`, the owner evidence worksheet, and the previously recorded deployment-path audit.

This is a source-content review only. It is not legal advice, production verification, browser/network testing, or approval to publish. No public policy page was edited in this audit.

## Privacy Policy

### Wording that is directionally accurate as a draft
- It clearly labels itself a draft and says the legal operator identity is not yet verified.
- It distinguishes the TakiyaHub brand from a verified registered company.
- It identifies account, profile, seller-application, marketplace and technical data categories.
- It states that seller identity-verification documents may remain in private storage after an account-deletion request and that their retention duration is not yet defined.
- It does not promise immediate deletion; it describes Admin review, a 30-day post-approval wait and possible outstanding-obligation blockers.
- It says AdSense and active affiliate tracking are not enabled in the inspected source at the time of drafting.

### Accuracy gaps to resolve before final publication
1. **Seller verification documents need a more precise description.** The source audit confirms that seller applications can collect legal name, shop name, business details, contact phone, business identifier type/number, primary evidence and optional supporting files in a private bucket. The current policy's short phrase “পরিচয়পত্রের নম্বর ও নথি” is incomplete as an inventory. The owner must approve the final plain-language categories after confirming the live form and storage configuration.
2. **Browser storage wording is too broad.** The source confirms cart IDs/quantities and a pending checkout reference in `sessionStorage`. The policy currently says “সেশন বা অস্থায়ী কার্ট-তথ্য” without naming sessionStorage or distinguishing it from cookies. Before publishing, describe only the verified app-created values and separately verify Supabase Auth/browser SDK storage and any provider-created identifiers.
3. **Processor disclosure is too generic.** The policy names Supabase and “third-party CDN” but does not identify jsDelivr, which the inspected app source uses to load Supabase JS. Add it only after confirming the deployed path and whether it remains in use. Confirm Supabase region, enabled services, subprocessors and actual hosting/CDN providers before naming a complete processor list.
4. **Technical/network data needs qualification.** “সেবা পরিচালনার লগ” is vague. Source inspection cannot establish actual IP/user-agent/referrer collection, CDN/server logs, access or retention. Obtain provider evidence; do not invent fields or retention periods.
5. **Retention and deletion remain incomplete.** The 30-day period is a cooling-off period after Admin approval, not the retention period for all data. Seller verification documents have no source-defined expiry. Backup, Auth, database, Edge Function, hosting and CDN log retention remain unknown. Keep the draft warning and do not publish a definitive schedule until verified.
6. **Privacy request route is incomplete.** The page directs users to in-account controls, but no tested signed-out access/correction/deletion route, identity-check procedure, response target or escalation process is established. Verify the listed email/phone are controlled and monitored before relying on them as privacy contacts.
7. **Purpose and sharing language needs operational/legal review.** “পরিচয় যাচাই”, “অর্ডার-সংক্রান্ত কার্যক্রম” and service-provider sharing should be mapped to enabled flows. New checkout/payment and buyer transfer are disabled in current browser source, while seller application verification is implemented. Do not imply dormant PortPos or download-function source is active processing.
8. **Children statement needs legal/operational review.** The sentence that the marketplace is not directed at children does not itself establish an age threshold, age-screening process or handling procedure. Do not add a specific minimum age without owner and legal confirmation.

## Terms

### Wording that aligns with inspected source
- It warns that seeing a cart or order-related screen does not prove payment or order confirmation.
- It says checkout/payment gateway and new seller digital-product uploads are currently disabled.
- It accurately says buyer download/transfer is fail-closed in the inspected source and avoids promising delivery for an earlier paid order.
- It marks legal operator, governing law and dispute clauses as awaiting review.

### Remaining issues
1. Confirm the exact enabled seller onboarding/listing/moderation flows before describing seller obligations as if every seller can currently publish a live product.
2. The page does not yet identify the contracting party, governing law, jurisdiction/forum, complaint route, consumer-rights process or seller-specific contractual allocation. These require qualified Bangladesh legal review.
3. Confirm the support email/phone are monitored and define a signed-out complaint route.
4. Do not add refund, payout, delivery or dispute promises until the corresponding production features and business process are verified.
5. Reconcile the final Terms with the actual deployed application and the standalone public-site route before publication.

## Affiliate Disclosure

- The current page says no active affiliate links or commission-based recommendations are included. This matches the inspected source inventory, which found no affiliate tracking URLs/scripts in the inspected app/public pages; this is not proof about uninspected production injections or future content.
- The page appropriately promises clear disclosure near future affiliate links and separation of sponsored/editorial content.
- Before any affiliate link is added, confirm the program's current written terms, allowed traffic methods, commission qualification, cancellation/return exclusions, payout threshold and tax treatment. The owner must personally accept the program terms.
- Before adding advertising or tracking, update Privacy disclosures for the actual provider, identifiers/cookies, recipients, consent/opt-out choices and data processing. No ad code, affiliate tracking or application is authorized by this audit.

## Cross-page and release controls

- The standalone Cloudflare public-content pages are a separate deployment path from the GitHub Pages Marketplace app. The audited GitHub Pages workflow does not publish the root policy files. Do not assume editing one copy updates the other.
- Keep root and standalone copies distinct until the intended serving route and publication target are approved; then perform a deliberate parity review.
- Do not publish this draft, create a Cloudflare project, change DNS, deploy, activate ads/analytics/affiliate tracking, enable payments/downloads, accept third-party terms or merge PR #159 as a side effect of this review.
- Keep PR #159 Draft, open and unmerged.

## Release decision

**Not ready for public policy finalization or publication.** The remaining blockers are verified legal operator/contracting party, provider and location inventory, browser/network identifiers, retention and deletion schedule, seller-document retention, monitored privacy/complaints route, legal review, and final deployment-target confirmation.

No public policy text, production setting, external account, feature flag, DNS record or deployment was changed by this audit.
