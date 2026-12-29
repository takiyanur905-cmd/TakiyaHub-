# TakiyaHub public-content site (Cloudflare Pages-ready source)

This directory is a separate static public-content site. It does not contain the Marketplace application, Supabase client, authentication code, checkout code, or private account pages.

## Cloudflare Pages settings (only after separate approval)
- Framework preset: None
- Root directory: `cloudflare-public-site`
- Build command: leave empty
- Build output directory: `.`
- No environment variables or secrets are required.

## Deployment method decision
Cloudflare Pages Direct Upload supports uploading a ZIP archive or a single folder through the dashboard. It does not require connecting GitHub to Cloudflare.
- Direct Upload is suitable when the owner wants to upload a prepared folder/ZIP manually.
- Important: Cloudflare says a Direct Upload project cannot later be switched to Git integration. If automatic Git-based deployments are wanted later, a separate new Git-integrated Pages project must be created.
- Dashboard drag-and-drop supports up to 1,000 files and 25 MiB per file; this static package is far below the file-count limit based on the current source audit.
- Do not create the Pages project or deploy until the owner explicitly approves the publication and the hostname choice.

## Before deployment
1. Confirm the final public hostname and owner/operator details.
2. Review Privacy Policy and Terms; they remain drafts until data processors, retention, complaint process, jurisdiction, and legal operator are confirmed.
3. Review all pages and links on mobile and desktop.
4. Confirm the Marketplace login link in the footer still points to the approved Marketplace URL.
5. Add canonical URLs and a sitemap using the final hostname. Do not publish guessed canonical URLs or a placeholder sitemap.
6. Publish only after separate owner approval. No Cloudflare account connection or deployment is authorized by this source preparation.

## Important
- The Marketplace remains a separate project and keeps its existing login-only signed-out entry screen.
- This public-content site is not a functioning marketplace. New checkout and new seller digital-file upload are inactive. The buyer download/transfer feature is fail-closed in the current Marketplace frontend source (`DIGITAL_FILE_TRANSFER_ENABLED = false`). Do not claim that existing paid-order downloads are available. The deployed backend/Edge Function state and any historical entitlements have not been independently verified.
- A `.pages.dev` hostname is only a candidate to test with AdSense. Acceptance and AdSense approval are not guaranteed.
- This folder contains no AdSense code, publisher IDs, ads.txt, affiliate links, analytics, or tracking scripts.

## Owner-selected project name and proposed hostname — 29 December 2026

- Display/project name selected by the owner: **TakiyaHub Digital Marketplace**.
- Proposed Cloudflare Pages project slug: `takiyahub-digital-marketplace`.
- Proposed default hostname to request: `https://takiyahub-digital-marketplace.pages.dev`.
- Hosting preference: free Cloudflare Pages static hosting, using the separate package above and the Direct Upload method described here (no GitHub account connection required for the upload).
- **Availability is not verified and the hostname is not reserved.** Cloudflare confirms the actual `pages.dev` hostname only during project creation. Do not add canonical URLs or a sitemap, advertise the URL as live, or treat this as a deployed site until the project is created and Cloudflare confirms the assigned hostname.
- The owner's choice of project name/hosting candidate is not authorization to connect an account, create a project, upload files, deploy publicly, change DNS, or publish unfinished legal/policy content. Each external publication step still requires separate explicit approval after the release blockers are addressed.
