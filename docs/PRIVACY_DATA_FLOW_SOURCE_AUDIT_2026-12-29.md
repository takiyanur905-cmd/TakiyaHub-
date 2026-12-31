# Privacy data-flow source audit — 29 December 2026

## Scope and evidence boundary

This is a source-only review of the PR #159 branch `feat/adsense-affiliate-public-site-release`, including `app.js`, `index.html`, `config.js`, the Supabase Edge Function source, relevant account-lifecycle and seller-document migrations, and `cloudflare-public-site/privacy.html`.

It does not inspect production Supabase settings/data, deployed browser storage/network traffic, provider contracts, server/CDN logs, backups, email delivery configuration, or third-party retention settings. It is not a legal opinion or a final Privacy Policy.

## Data-flow inventory

| Data category | Source-level collection/use | Destination / access boundary | Current state and policy treatment |
|---|---|---|---|
| Account credentials and identity | Signup/login uses email and password; signup also sends display name as Auth user metadata. Password reset, confirmation resend, email change and password update are supported. | Supabase Auth, via the configured project. | Source confirms Auth calls; actual email delivery provider, message retention, Auth logs and production settings are not verified. |
| Profile | Display name, phone, role and active status are read; users can update approved profile fields. | Supabase Database `profiles`; owner/admin access rules are in the application/schema. | Profile data is part of active account functionality. |
| Seller application | Legal name, shop name, business description, contact phone, business identifier type/number, primary business evidence and optional supporting PDF/JPG/PNG files. | Supabase Database seller application/document metadata and private Storage bucket `seller-application-documents`. Bucket is defined private; source allows a primary file up to 10 MB and up to five additional files, with per-file and aggregate limits. Admin UI requests signed document links with 300-second expiry. | Seller application evidence upload is implemented. Treat these as high-risk personal/business documents. Exact production access configuration and retention are unverified. |
| Public catalog and seller listings | Product title, description, category, price, delivery type and moderation state. | Supabase Database; product file metadata and private `takiya-product-files` Storage bucket where applicable. | Catalog/listing functionality exists. New digital-product file upload is disabled by `config.js` (`digitalFileUploadEnabled: false`) in this source. |
| Cart and pending checkout | Cart item IDs/quantities in `sessionStorage` under `takiyahub_cart_v1`; pending checkout reference (order ID, cart signature, user ID) under `takiyahub_pending_checkout_v1`. | Browser tab session storage. | Cart/session data is explicitly stored in sessionStorage. It is not a server-side retention period; browser lifecycle/cleanup should be explained carefully. |
| Orders and marketplace activity | Order IDs/status/totals/timestamps, order items and product snapshots, seller applications, payout requests/events, account lifecycle requests, and related status/review notes. | Supabase Database with RLS/RPC access boundaries. | Some functions and schema exist, but new checkout/payment creation is disabled in the current browser configuration. Historical/previous records may still exist; no production records were queried. |
| Billing information (conditional) | PortPos Edge Function source accepts customer name, email, phone and billing address (street, city, state, postal code, country) when creating a payment invoice. | If invoked successfully, the function sends these fields to PortPos and records payment-attempt metadata in Supabase. | The browser config has `portposCheckoutEnabled: false`; this is dormant integration source, not proof that checkout or PortPos processing is live. Live Edge Function deployment/credentials/provider settings were not inspected. Do not describe this as active collection without production evidence. |
| Digital download (conditional) | Download function authenticates the customer, checks paid entitlement and records a download grant before creating a short-lived signed URL. | Supabase Edge Function, Database and private Storage. | Browser feature flag is hardcoded `DIGITAL_FILE_TRANSFER_ENABLED = false`. Function source exists, but deployment and live invocation state are unverified. |
| Account deletion | Deletion request reason, owner/request IDs, Admin review metadata, status and scheduled date. Worker checks orders, seller orders, refunds, payout/payable blockers, anonymizes profile/seller listing fields, removes eligible seller product-file objects, and soft-deletes Auth user. | Supabase Database, Storage and Auth. | SQL sets a 30-day cooling-off period after Admin approval. This is **not** a general data-retention period. Worker source enumerates/removes product-file objects; seller identity-document metadata/object retention is explicitly preserved privately for legal review in SQL comments. No expiry date for those identity documents is defined. |
| Technical/network metadata | Browser requests go to GitHub Pages hosting, jsDelivr for Supabase JS, and the configured Supabase project. | Hosting/CDN/provider infrastructure may process connection metadata (for example IP address, user agent, request and security logs). | Source cannot establish provider log fields, locations, access, retention or subprocessors. |
| Advertising/analytics/affiliate | No direct Google Analytics/gtag, Meta Pixel, AdSense publisher code, affiliate tracking URL or tracking script was found in the inspected app HTML/JS and standalone public pages. | None identified in the inspected source. | Source-level absence only; it does not prove absence of provider/hosting/CDN logs or uninspected production injections. No active AdSense/affiliate tracking is evidenced here. |

## Confirmed external service references

1. **GitHub Pages** is the current Marketplace application hosting path according to the repository's `main` deployment workflow and README. That workflow publishes the application shell files only.
2. **jsDelivr** loads `@supabase/supabase-js@2` from `cdn.jsdelivr.net` in `index.html`. The major-version-only CDN URL is not pinned to an exact release; pin a reviewed version before a future production deployment to improve reproducibility and change control.
3. **Supabase** is the configured Auth/Database/Storage/Edge Function platform. The browser config contains a publishable key, not a service-role key.
4. **PortPos** appears in dormant payment-function source. Current frontend config disables checkout. Actual live provider use is not established.
5. **Cloudflare Pages** is only a candidate for the separate public-content package; no project/deployment was created or verified in this audit.
6. The Auth email sender/provider is **unknown** from the inspected repository source. Do not name Gmail, Resend, Supabase default mail, or any other provider without owner evidence.

## Important policy accuracy findings

- Distinguish seller verification-document upload (implemented for seller applications) from seller digital-product upload (disabled by config).
- Distinguish cart session storage from cookies. The source explicitly writes cart and pending checkout values to `sessionStorage`. Supabase Auth is initialized without a custom storage adapter; this source review alone does not establish the exact deployed SDK storage key/lifecycle.
- Do not promise immediate complete deletion. The SQL describes a 30-day wait after Admin approval and unresolved financial/order obligations can block deletion.
- Do not describe 30 days as the retention period for all records. Seller identity verification documents are explicitly retained privately for legal review, but no duration is defined in the inspected source. Database backups, Auth logs, Edge Function logs, hosting/CDN logs and other record retention periods are not specified here.
- The current deletion worker's file-removal list is derived from seller product-file metadata. Seller application identity documents are a separate private bucket and the SQL expressly says they are retained; policy must state this distinction accurately.
- The account UI provides an in-account deletion request route. A tested off-login privacy-request route, identity-verification procedure, response target and monitored privacy contact are not established.
- The Privacy page lists contact channels, but owner control and monitoring of those channels remain unverified.
- PortPos billing fields and download function source must be disclosed as active processing only if their production activation is verified. Current source flags indicate checkout and buyer transfer are disabled.

## Required owner/provider evidence before final Privacy Policy

1. Confirm actual production Supabase products, region, Auth settings, email sender, backup settings, Storage policies and provider/subprocessor locations.
2. Set and approve a specific retention period and deletion trigger for seller identity documents; verify any legal basis and actual bucket lifecycle.
3. Confirm database/Auth/Edge Function/hosting/CDN log and backup retention with each provider.
4. Confirm whether PortPos Edge Function is deployed, whether credentials/configuration exist, and whether any payment attempts or billing data have been processed.
5. Confirm whether download and product-file validation functions are deployed and enabled, despite frontend flags.
6. Run a clean-browser network/storage inspection on the actual deployed site (signed-out and signed-in) to verify cookies, local/session storage, IndexedDB, service workers, request destinations, headers and identifiers. Save only redacted evidence.
7. Approve an off-login privacy request contact, identity verification process, response target and escalation route; verify the published email/phone are controlled and monitored.
8. Pin the Supabase JS CDN dependency to an exact reviewed version before the next public deployment.

## Decision

This audit improves the internal evidence inventory but does not make the Privacy Policy final. Do not publish a definitive processor list, cookie statement, retention schedule, email provider name, legal operator, or deletion promise until the corresponding owner/provider evidence is checked. No production setting, account, deployment, DNS, provider connection or feature flag was changed by this audit.
