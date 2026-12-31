# Public Website, Privacy and Legal Readiness Audit
**Audit date:** 28 December 2026  
**Audited baseline:** `74b26cfb5280efe1120b544dac04e0c9d64131f5`  
**Follow-up source review:** `6b28be13e13cc0f79ec4799128232ba0f6d253e6` (29 December 2026)  
**Scope:** Read-only review of the public information pages and discovery of publication blockers. This is not legal advice, a security certification, or a live-site test.

## Executive result
The draft has a coherent public information structure and clearly distinguishes the current Marketplace limitations. It is **not ready for AdSense application or final legal publication**. The remaining blockers are concrete: final legal operator identity, privacy/data lifecycle facts, governing-law and complaint details, final domain/hosting, and review of the actual deployed public pages.

## What was inspected
- `public.html`, `about.html`, `contact.html`
- `privacy.html`, `terms.html`, `affiliate-disclosure.html`
- `guides/index.html`
- `robots.txt`, `sitemap.xml`
- `scripts/check-public-content-pages.js`
- The AdSense/Affiliate release checklist and Bangladesh affiliate research note.

## Findings — already in good shape
1. **Public content is separate from login:** the information hub and guides are separate static pages; the existing signed-out login-only Marketplace boundary is explicitly preserved by the validation script.
2. **Clear current limitations:** public copy says the payment gateway, buyer digital download/delivery, and new seller digital-file upload are not active. The Terms and public hub warn that cart/order screens do not mean payment or delivery is complete. The public-page validator now guards these disclosures against accidental removal.
3. **Contact details:** the owner-approved business email and phone are present as clickable email/telephone links. No street/postal address is published.
4. **Brand representation:** “TakiyaHub Digital Solutions” is described as a selected brand/operator name, not as a registered company.
5. **Commercial transparency:** the affiliate disclosure says there are currently no active affiliate links and promises clear disclosure if links are added.
6. **Basic crawl metadata:** public pages have Bengali language metadata, titles, descriptions, canonical URLs and index/follow directives. The sitemap lists the ten intended public pages.

## Blockers and risks requiring resolution

### A. Privacy Policy — not final
The current draft identifies account/profile, seller application, marketplace and technical/log information, and names Supabase as an infrastructure provider. However, it does not yet provide verified answers for:
- Actual categories of logs, IP/device identifiers, cookies, session storage and third-party CDN requests.
- Exact purposes and lawful/contractual basis for each data category.
- Which providers receive which data, their relevant roles, and cross-border processing locations.
- Actual retention periods for account data, seller identity documents, support records, security logs, backups and financial records.
- How a person submits an access/correction/deletion request, how identity is checked, response expectations, and which records cannot be deleted and why.
- Whether any analytics, crash reporting, CAPTCHA, email delivery or other processors are enabled in the deployed app.
- A complete advertising/cookie disclosure before AdSense or other ad technology is enabled. The current draft only says these may be added in future; that is not sufficient once such technology is actually deployed.

**Required action:** verify these facts against the production configuration and actual data flows. Do not invent retention periods or claim a provider is used unless verified.

### B. Terms — not final
The current Terms appropriately state that payment is not active and seller upload is disabled. Still unresolved:
- The legal contracting party/operator's full legal identity and service address.
- Governing law, competent courts/forum and complaint/escalation process.
- Consumer rights, cancellation/refund and service remedies that apply when relevant functions are activated.
- Seller and buyer responsibilities, prohibited content, intellectual-property complaints and takedown process.
- Effective date, versioning and how material changes are communicated.

**Required action:** have the final operator details and Bangladesh-specific obligations reviewed by a qualified local legal professional before treating these terms as binding.

### C. Public identity and address
The public brand label and email/phone have owner approval. The brand label is not proof of legal registration. A physical address remains intentionally unpublished pending verification against the current Trade License and separate approval. Do not substitute an assumed address.

### D. AdSense / technical publication
- The current canonical URLs and sitemap use the GitHub Pages project path `/TakiyaHub-/`. This accurately describes the current project URL but does not resolve Google's standard AdSense signup URL requirement.
- The repository `robots.txt` is under the project path on GitHub Pages, not the host's origin-root `/robots.txt`. Revisit after choosing the final domain/hosting.
- A custom domain or eligible root-level hosting arrangement is still required before standard AdSense signup. No purchase or migration is authorized by this audit.
- The root page remains login-only. Public pages exist separately, but whole-site review may still be affected. Do not change the login experience without a separate decision.
- Static source checks do not prove that deployed pages render, are indexed, load quickly, or have no browser-console errors. A deployed mobile/desktop smoke test is still required after an authorized deployment.

### E. Affiliate readiness
- Star Tech, FabriSquad and Daraz remain research candidates only.
- No eligibility has been confirmed for the owner's actual traffic source/account, and no program has been applied to or accepted.
- Before joining, verify current publisher eligibility, permitted traffic/content channels, payout method, minimum threshold, tax/document requirements, attribution and prohibited promotion methods.
- Add no affiliate links or tracking until the owner selects a program, personally accepts its terms, and approves the content/link change.

## Owner decision register
These are genuine owner/legal decisions, not facts the development team should guess.

| Decision | Current state | Needed before |
|---|---|---|
| Full legal operator name and legal form | Brand name approved; legal identity unverified | Final Terms/Privacy and publisher accounts |
| Registered/trade-license address for public notices | Not published; needs document match and explicit approval | Final legal pages and some program applications |
| Data retention schedule by category | Not confirmed | Final Privacy Policy |
| Deletion and access request procedure | Draft mentions account feature; operational route/response process unverified | Final Privacy Policy |
| Actual third-party data processors and cross-border data flow | Supabase identified; full deployed processor inventory unverified | Final Privacy Policy and ad/analytics activation |
| Governing law, dispute forum and complaint process | Not confirmed | Final Terms |
| Root page login-only or public landing page | Login-only retained by prior instruction | AdSense site review readiness |
| Custom domain / root-level hosting | Not selected; no purchase authorized | AdSense application |
| Affiliate program selection | Star Tech / FabriSquad / Daraz are research candidates | Affiliate links and application |
| Google publisher account and publisher ID | Not supplied/verified | AdSense code and ads.txt |

## Release recommendation
- **Public-content draft:** continue editorial and technical QA.
- **Privacy/Terms:** keep marked as drafts until the owner supplies verified legal/operational facts and obtains appropriate local review.
- **AdSense:** blocked pending eligible domain/hosting, whole-site decision, privacy/consent readiness, ownership verification and publisher account.
- **Affiliate:** blocked pending program choice, current eligibility/payout verification, owner acceptance of terms and approved links/disclosures.
- **Deployment:** not authorized by this audit. PR remains Draft and unmerged.

## Follow-up correction (29 December 2026)
The Cloudflare Pages-ready copies of `about.html` and `contact.html` previously contained an unverified statement naming a Trade License business. That statement was removed from both pages; they now use the same cautious brand-only wording as the Privacy and Terms drafts. The correction was read back from GitHub and validated by the four pull-request workflows on commit `6b28be13e13cc0f79ec4799128232ba0f6d253e6`.

## Audit limitation
This review inspects repository source, including the follow-up revision noted above. It does not independently verify the deployed website, Supabase production settings, provider contracts, actual log retention, Trade License details, legal registration, or any third-party account eligibility.


## Source-level data-flow evidence review (28 December 2026)

This section records what was found in the application source, not what is assumed to be enabled in every deployed environment.

| Data / processing | Source evidence | Privacy-policy implication |
|---|---|---|
| Authentication | Browser app calls Supabase Auth for signup, password login, password recovery, email confirmation resend, email change and password update. | Explain account identifiers, authentication/session processing, recovery and confirmation messages. Confirm Auth email provider, logs and data location in the live project. |
| Profile | Authenticated app reads profile display name, phone, role and active status. | Disclose user-supplied profile data and account administration use. |
| Seller verification | Seller application captures legal name, shop name, description, contact phone, identifier type/number and supporting documents. Documents are stored in private Supabase Storage bucket `seller-application-documents`; the Admin UI creates short-lived signed links (300 seconds) to inspect them. | This is sensitive identity/business documentation. Specify access roles, exact purpose, processor/location, security, retention and complaint route. Do not imply that documents are immediately erased on account deletion. |
| Marketplace activity | App reads/writes product listings, seller application status, orders, order items, payment records, payout requests/events, refunds and help/support-related data where enabled. | Publish a verified inventory of the data actually collected and which features are currently live. Distinguish draft/disabled features from active processing. |
| Browser session data | Source explicitly uses `sessionStorage` for cart contents and a pending checkout reference. No direct `document.cookie`, Google Analytics/gtag or Meta Pixel usage was found in the inspected `index.html` and `app.js`. | Describe session storage and its purpose. Absence of these strings is not proof that no server/CDN cookies, browser identifiers, Supabase Auth persistence, or infrastructure logs exist. Verify with a clean-browser network/storage inspection. |
| Third-party frontend library | `index.html` loads Supabase JS from jsDelivr CDN; app connects to the configured Supabase project using a browser publishable key. | CDN and Supabase are external providers that may receive connection metadata such as IP address, user agent and request information. Confirm current provider terms, locations, sub-processors and logs. |
| Account deletion | A trusted worker requires an active Admin, checks open order/refund/payout/payable blockers, anonymizes profile and seller/listing fields, removes eligible private product files, and soft-deletes the Supabase Auth user. Seller verification documents are explicitly retained privately for legal review in the current SQL comments and are not removed by the worker. | The current policy must not promise complete immediate erasure. Disclose the anonymization/deletion sequence, identity-document retention exception, legal basis, retention period and request/appeal contact after those facts are confirmed. |
| Financial and order records | Account deletion is blocked by open customer/seller orders, open payout requests, nonzero seller payable balance and open refund requests. | Some records may remain for obligations, reconciliation or legal requirements. Define exact record categories and retention periods with accounting/legal review. |

### Specific source findings
- `config.js` exposes only the Supabase publishable key; no service-role key is present in browser configuration.
- `app.js` initializes Supabase JS without an explicit custom Auth storage adapter. The exact persisted browser keys and lifecycle should be confirmed against the deployed SDK version and browser behavior before describing them as cookies or local storage.
- Seller identity files use a private Storage bucket; Admin-generated signed URLs are requested with a 300-second expiry.
- The deletion worker checks unresolved financial/order obligations before processing. It redacts seller application identity fields and anonymizes the profile, but the SQL explicitly says verification documents are retained privately for legal review. No retention duration for those documents is defined in the inspected migration.
- The current code source review did not find direct analytics or ad tags in the inspected root HTML and main app JS. This is not a complete network-level audit of hosted resources, edge logs, CDN requests, or future third-party integrations.

### Owner / operator verification still required
1. Confirm the exact deployed Supabase Auth settings, email provider, log retention, database backups and Storage object lifecycle.
2. Confirm whether seller identity documents must be retained after account closure, the legal basis and exact retention period, and who may access them.
3. Confirm how users can submit privacy requests if they cannot log in, and how identity is verified before responding.
4. Confirm all active processors and their processing locations, including Supabase, jsDelivr and any mail delivery service.
5. Run a browser network/storage inspection against the actual deployed site before making definitive statements about cookies, local storage, IP/device identifiers, analytics or third-party scripts.

**Important:** this evidence review does not make the Privacy Policy final. Do not copy technical implementation details into a public policy until the owner confirms the deployed configuration and legal review confirms the disclosures.

## Separate static-hosting package (source-only follow-up)
- The public guide library now includes an original Bengali article explaining affiliate commission attribution, last-click rules, reader-facing disclosures, privacy/tracking considerations, and the uncertainty of affiliate income. The article is informational only; no affiliate links or tracking were activated.
- A separate static public-content copy now exists under `cloudflare-public-site/` for a possible root-level Cloudflare Pages deployment. It contains only public information pages, guides, static CSS, 404 handling, root robots.txt and security response headers.
- The package does not include the Marketplace app, Supabase client, authentication, checkout, account screens, secrets, ad code, publisher IDs, affiliate links, analytics or tracking.
- Its footer links to the existing Marketplace login URL; its internal home navigation stays inside the static public site. The Marketplace's login-only root and application source remain unchanged.
- Canonical URLs and sitemap are intentionally omitted from this package until a final hostname is selected. The deployment README lists the remaining steps.
- This is source preparation only. It has not been deployed or tested against a live Cloudflare account, DNS, browser, crawler or AdSense review. The package does not resolve the open legal/privacy facts or guarantee AdSense acceptance.


## Marketplace feature-state reconciliation (28 December 2026)

A follow-up source inspection compared the public site's inactive-feature notices with the Marketplace frontend configuration and the buyer download Edge Function. This is source evidence only; no live endpoint, production order, or current customer entitlement was queried.

| Capability | Source-level state on the audited branch | Evidence / boundary |
|---|---|---|
| New seller digital-file upload | **Disabled by default** | `config.js` sets `digitalFileUploadEnabled: false`; the frontend requires an explicit boolean opt-in before Storage upload and trusted byte validation. |
| New customer checkout / order creation | **Disabled** | `config.js` sets `portposCheckoutEnabled: false`; both direct order and cart checkout paths check this flag before calling `create_order`. |
| Buyer download for an already entitled digital order item | **Frontend feature is fail-closed / disabled in this audited HEAD** | `app.js` sets `DIGITAL_FILE_TRANSFER_ENABLED = false`. The current frontend therefore does not expose the buyer download/transfer path. A related Edge Function may exist in source, but its deployment and live entitlement behavior were not independently verified. |
| Refund request/completion | **Disabled in the browser app** | `REFUND_REQUESTS_ENABLED = false` and `REFUND_COMPLETION_ENABLED = false`. This does not by itself prove the live refund schema/provider state. |

### Documentation discrepancy and required handling

An earlier intermediate source review described an enabled buyer download path. That statement was superseded by the exact-source follow-up below: `DIGITAL_FILE_TRANSFER_ENABLED = false` and the current frontend path is fail-closed. The public copy therefore correctly avoids promising delivery or existing-order downloads. No production Edge Function or historical entitlement state has been verified.

Until that verification is complete:
- Do not claim that new digital products can be purchased or delivered.
- The frontend buyer download/transfer feature is disabled in the audited source (`DIGITAL_FILE_TRANSFER_ENABLED = false`); do not claim existing paid-order downloads are available.
- Keep the public Terms and Privacy Policy marked as drafts.
- Do not enable seller upload, checkout, refunds, or change the buyer download flag as part of this documentation audit.

The separate Quality Checks should assert the buyer download/transfer flag remains fail-closed, alongside fail-closed tests for seller upload and PortPos checkout. Passing those tests proves the checked source contract in CI, not deployment state or historical customer entitlements.


## Follow-up verification — 29 December 2026

A follow-up read of the exact PR #159 source revision `67aa3b5d30070a1af0b49bf821ad13b340f8f9b3` found that `app.js` sets `DIGITAL_FILE_TRANSFER_ENABLED = false`. This is the controlling frontend feature flag for buyer download/transfer and means the buyer-facing download path is fail-closed in that revision. Earlier statements in this audit that described the frontend download path as enabled were based on a different source state and are superseded by this follow-up. The related Edge Function's existence does not establish that it is deployed or that downloads are available. The public copy, deployment note, checklist, and validator have been aligned with this source fact. This remains a source-level check; no production deployment, customer order, entitlement, or live Edge Function was queried.


## Follow-up identity consistency check — 29 December 2026

A comparison of the two public-site copies originally found an owner-verification issue. **This specific copy mismatch was corrected on 29 December 2026**: the unsupported Trade License business-name statement was removed from Cloudflare About and Contact, and the cautious brand-only wording is now consistent across the Cloudflare and repository-root public pages. The corrected files were read back from GitHub and verified.

The underlying owner-verification issue remains open: the actual legal operator, full legal name and legal form still have not been verified against the current Trade License or an official registry. The correction deliberately does not substitute another guessed business name.

**Required owner action:** verify the exact legal operator and spelling against current official documents and approve one public statement. Do not publish an address from assumptions. Until the legal identity and remaining privacy/terms details are confirmed, Privacy and Terms remain drafts and publication remains blocked.

This follow-up is a source comparison only. No Trade License document, registry record, deployed page, or external account was accessed to verify the legal identity.


## Release-gate revalidation — 29 December 2026

**Exact source snapshot reviewed:** PR #159 HEAD `11504a17604ae277a6c4eb0e7cf918362e51f3b2`.  
**Scope:** repository source and GitHub Actions metadata only. No live hosting account, deployed website, DNS, Supabase production settings, Trade License, AdSense account, or affiliate account was accessed.

### Static package inventory and deployment contract
- `cloudflare-public-site/` contains 16 files: 12 HTML pages (public home, About, Contact, Privacy, Terms, Affiliate Disclosure, four guides, guide index and 404), shared CSS, Cloudflare `_headers`, root `robots.txt`, and deployment README.
- The deployment README specifies a no-build static project with `cloudflare-public-site` as the root and `.` as output directory. No environment variables or secrets are required by this static package.
- The package excludes Marketplace application/authentication code and has no ad code, publisher ID, ads.txt, affiliate links, analytics or tracking.
- The static pages intentionally have no canonical URL or sitemap until a final hostname is selected. The root-level GitHub Pages copy still uses the repository-path canonical and sitemap; that is not a substitute for final root-domain configuration.
- The package includes a 404 page and response headers for content-type sniffing, referrer policy, framing and browser permissions. Its page validator checks internal references, Bengali language/title, skip navigation, main landmark, no page scripts, and the inactive-feature disclosure.
- The packaging workflow checks the 16-file inventory, creates a ZIP, runs `unzip -t`, checks that the archive contains 16 files, and uploads a GitHub Actions artifact with a 7-day retention period. This is a temporary CI artifact, not a permanent hosting location or deployment.

### Exact-head CI evidence
On `11504a17604ae277a6c4eb0e7cf918362e51f3b2`, the four pull-request workflow runs returned completed/success:
1. Public Monetization Content Checks.
2. Package Cloudflare Public Site.
3. Combined delivery and refund draft runtime gate.
4. TakiyaHub quality checks.

These results establish that the configured CI jobs passed for that source revision. They do not establish a deployed website, browser rendering, crawler access, DNS/hostname ownership, legal compliance, AdSense eligibility/approval, affiliate eligibility, or revenue.

### Consolidated release gates
| Gate | Evidence-based state | Required closure |
|---|---|---|
| Source and package CI | Passed on the exact HEAD above | Re-run only after relevant source changes or a required release run |
| Static package and ZIP | 16-file inventory and ZIP integrity are checked by CI | Owner chooses deployment route and approves publication |
| Public hostname / canonical / sitemap | Not selected; Cloudflare package deliberately omits canonical and sitemap | Select and verify final hostname, then add exact canonical URLs and sitemap |
| Legal operator identity | Public-copy wording is now consistent and avoids an unverified legal-name claim; actual legal operator remains unverified | Owner verifies exact legal operator and spelling against current Trade License; approve the final public statement |
| Public address | Not published | Verify against current official document and separately approve publication, if needed |
| Privacy data lifecycle | Incomplete; seller verification documents have no source-defined retention period | Confirm live processors, data locations, cookies/identifiers, logs/backups, retention and deletion-request procedure |
| Terms / complaints | Governing law, forum, complaint escalation and final contracting party unresolved | Obtain qualified local legal review and owner approval |
| Live site/browser/crawler | Not tested; no deployment | After approved deployment, test all public URLs on mobile/desktop, internal/external links, browser console, robots/sitemap and crawler reachability |
| AdSense | No application, publisher ID, ad code or ads.txt | Resolve eligible hostname, site ownership, legal/privacy/consent requirements and owner approval; approval remains Google's decision |
| Affiliate | Research only; no program selected or terms accepted | Owner selects and personally accepts current program terms; then approve disclosed links and tracking/privacy changes |

### Release decision
**Decision remains: NOT READY for public deployment, AdSense application, or affiliate activation.** The source/CI preparation gate is green, but owner/legal, hostname, privacy, and live verification gates remain open. Keep PR #159 Draft and unmerged. Do not deploy, merge, connect external accounts, buy a domain, alter DNS, activate payments/uploads/downloads, or submit monetization applications without explicit owner approval.


## Exact-head CI and content recheck — 29 December 2026

- PR #159 exact HEAD checked: `b91aed1ca5711e036a3013e7da1f35e8e8c79459`.
- The `Public Monetization Content Checks` push workflow completed successfully (run `52442485607`; job `public-content` succeeded). This validates the repository's scripted content/SEO/local-link/login-boundary/inactive-feature checks at that exact commit.
- The workflow produced no artifacts; this is expected because it is the content-validation workflow, not the static-site packaging workflow.
- The Cloudflare package workflow separately validates the 16-file inventory, creates the ZIP, tests archive integrity and uploads a seven-day artifact. It has not yet been re-run for the current legal-copy edits; those edits under `cloudflare-public-site/` should trigger that workflow on the next commit.
- A source comparison found the Cloudflare Privacy/Terms drafts stated an unverified Trade License business name, while the root copies correctly left the legal operator unresolved. The Cloudflare drafts have now been changed to state that the legal operator remains unverified and that TakiyaHub Digital Solutions is only the selected display brand. This removes the unsupported legal-identity assertion without inventing a replacement.
- The PR remains Draft, open and unmerged. No deployment, domain/DNS action, AdSense or affiliate activation is authorized. The legal identity, privacy lifecycle, jurisdiction/complaints, hostname and live browser/crawler gates remain open.


## Privacy and Terms source-to-copy follow-up — 29 December 2026

**Review target:** PR #159 documentation-only HEAD `fce3a8220b70b6f6b6b5ade29e10385dbb30a915`.  
**Files compared:** root `privacy.html` and `terms.html`; `cloudflare-public-site/privacy.html` and `cloudflare-public-site/terms.html`; this audit's earlier source-level data-flow evidence.  
**Method/limit:** read-only repository-source comparison. No production Supabase dashboard, provider contract, deployed browser session, DNS, or live network trace was accessed.

### Confirmed consistency
- Root and Cloudflare Privacy/Terms copies consistently describe TakiyaHub Digital Solutions as a selected display/brand name, not as a verified registered company or confirmed legal operator.
- Both Privacy copies identify account/profile, seller-application, marketplace and technical/session information; name Supabase; state that AdSense and affiliate tracking are not currently active; and leave exact retention periods unresolved.
- Both Terms copies state that payment is inactive, new checkout/order creation and seller file upload are disabled, and buyer download/transfer is fail-closed. They do not promise delivery for earlier paid orders.
- Both copies provide the same contact email and phone. No postal address is invented or published.

### Remaining policy gaps — do not fill by assumption
1. **Processor inventory is too general for a final policy.** The public Privacy copy names Supabase and says some libraries may load from third-party CDNs, but does not name the inspected jsDelivr delivery of the Supabase browser library. The source audit also identifies Supabase Auth/Database/Storage. Confirm the deployed provider list, provider roles, subprocessors and processing locations before naming them publicly.
2. **Email delivery is unresolved.** Authentication flows include confirmation/recovery-related messages in source, but the live Auth email provider and any separate mail processor have not been verified. Do not name a mail vendor or imply a configured SMTP provider without production evidence.
3. **Technical identifiers are not fully inventoried.** Source references sessionStorage for cart/pending checkout state; absence of direct cookie/analytics tags in inspected files does not prove absence of Supabase SDK persistence, CDN/server logs, IP/user-agent processing, or other infrastructure identifiers. A clean-browser storage/network inspection on the deployed site remains required.
4. **Retention schedule is incomplete.** The policy itself admits that backups, logs, seller identity documents and deletion time limits are not fully defined. The account-deletion source review records a 30-day post-Admin-approval waiting period and an explicit private-retention exception for seller verification documents, but no duration for that exception. Do not describe the 30-day wait as a universal data-retention period or promise complete immediate erasure.
5. **Privacy request handling is incomplete.** The policy points users to in-account features but does not yet establish an off-login access/correction/deletion request route, identity-verification method, response target, appeal/escalation route, or a clear explanation of which records may remain and why.
6. **Terms remain incomplete.** The public Terms still defer the contracting party, governing law, dispute forum and complaint escalation to later legal review. Seller/product clauses describe general expectations; verify which seller/listing features are actually enabled before presenting them as current service capabilities. Payment/refund terms must be added only when those functions are approved for activation.
7. **Advertising disclosure is conditional, not launch-ready.** The current text correctly says AdSense and affiliate tracking are not active. Before adding either, update the policy for the actual provider, cookies/identifiers, consent or opt-out controls where required, data recipients, and affiliate-link disclosure; then re-run browser/network checks.

### Required evidence and owner decisions
- Export or inspect the production Supabase Auth, Database, Storage, backup, logging and email settings without sharing secrets; record provider names, regions, retention and deletion behavior.
- Confirm whether seller identity documents are retained after account closure, the legal/operational reason, authorized access roles and a defined deletion/review date.
- Define a contact route usable by people who cannot sign in, identity checks, response expectations and escalation for privacy requests.
- Verify actual cookies, session/local storage, network destinations and third-party scripts in a clean browser against the deployed public and app origins.
- Confirm the legal contracting party, governing law/forum, complaint route, consumer and seller obligations with qualified Bangladesh legal review.
- Only after the above evidence is confirmed, revise both root and Cloudflare policy copies together and add regression checks for the agreed disclosures.

### Follow-up disposition
No public policy wording was changed in this follow-up because the missing facts require owner/provider evidence. Keep Privacy and Terms visibly marked as drafts; keep deployment, AdSense application, affiliate activation and PR merge blocked pending the relevant approvals. This audit is not legal advice or a certification of production behavior.


## Owner-reported Trade License name — 29 December 2026

The owner has stated in this conversation that the current Trade License business name is **“সরকার এন্টার প্রাইজ”**. Record this as an owner-reported exact spelling for the legal-identity workstream, distinct from the public display brand **TakiyaHub** (also previously styled “TakiyaHub Digital Solutions”). The owner has previously described the business form as a sole proprietorship; that classification remains owner-reported and should be confirmed against the current license/official record and qualified Bangladesh legal review before final publication or publisher-account submission.

**Verification boundary:** no Trade License image, registration number, issuing authority, validity date, or underlying government record was inspected in this review. Therefore this update does not independently certify the spelling, current validity, proprietor identity, legal form, or registered address. Do not reintroduce the former unsupported public claim or publish the legal name/address in public Privacy/Terms/About/Contact until the owner separately approves the exact public disclosure and legal review confirms the contracting party. The legal-operator release gate remains open; the owner has supplied the name, but document/official-record verification and legal approval are still outstanding.


## Public CSS accessibility and responsive-source review — 29 December 2026

**Review target:** PR #159 branch after the owner-reported Trade License name documentation update. **Scope:** cloudflare-public-site/public.css and existing public-page source checks. This is a source-level review only; no deployed browser, screen reader, real-device viewport, or user testing was performed.

### Checks completed
- Responsive layout uses a flexible content width (min(900px, 92%)), wrapping header/navigation, adaptive card grid (auto-fit with a 220px minimum), clamped article padding and a mobile breakpoint at 620px.
- Body text defaults to 16px with 1.75 line-height; heading sizes and hero title use responsive sizing.
- Keyboard focus has a visible 3px outline with offset; a skip link is positioned into view on focus. Existing page validator checks skip navigation and a main landmark.
- Reduced-motion preference is respected by suppressing smooth scrolling and minimizing animation/transition durations.
- Approximate WCAG AA contrast calculations from the authored CSS palette: brand link #4f46e5 on white 6.29:1; muted navigation/footer #5d6880 on white 5.59:1; eyebrow #0f766e against the lighter hero gradient endpoint #e9fbf6 5.11:1; focus teal #0f766e on white 5.47:1; note text #755000 on #fff8e8 6.83:1; muted hero text on gradient endpoints 4.94:1 and 5.22:1. These sampled authored color pairs exceed 4.5:1 for normal text.
- No CSS defect requiring an immediate source change was identified in this bounded review.

### Limits / remaining verification
- Contrast calculations cover sampled declared colors, not every rendered state, anti-aliasing, browser theme, image, user override, or dynamically inserted content.
- Responsive CSS does not prove there is no horizontal overflow on real devices. Test narrow Android viewport, landscape, 200% zoom, keyboard-only navigation, screen-reader landmarks/link names, and form validation after an authorized live/staging target is available.
- The prefers-reduced-motion rule is present, but actual browser behavior has not been exercised.
- No axe/Lighthouse/WAVE result or WCAG conformance claim is made.

### Disposition
Record as a positive source-level accessibility check only. Do not label the site fully accessible or production-ready. Keep deployment and monetization gates unchanged; no live service, user data, or account settings were accessed.
