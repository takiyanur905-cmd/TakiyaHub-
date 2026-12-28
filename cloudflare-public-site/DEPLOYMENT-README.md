# TakiyaHub public-content site (Cloudflare Pages-ready source)

This directory is a separate static public-content site. It does not contain the Marketplace application, Supabase client, authentication code, checkout code, or private account pages.

## Cloudflare Pages settings (only after separate approval)
- Framework preset: None
- Root directory: `cloudflare-public-site`
- Build command: leave empty
- Build output directory: `.`
- No environment variables or secrets are required.

## Before deployment
1. Confirm the final public hostname and owner/operator details.
2. Review Privacy Policy and Terms; they remain drafts until data processors, retention, complaint process, jurisdiction, and legal operator are confirmed.
3. Review all pages and links on mobile and desktop.
4. Confirm the Marketplace login link in the footer still points to the approved Marketplace URL.
5. Add canonical URLs and a sitemap using the final hostname. Do not publish guessed canonical URLs or a placeholder sitemap.
6. Publish only after separate owner approval. No Cloudflare account connection or deployment is authorized by this source preparation.

## Important
- The Marketplace remains a separate project and keeps its existing login-only signed-out entry screen.
- This public-content site is not a functioning marketplace: payment gateway, buyer digital download/delivery, and new seller digital-file upload remain inactive.
- A `.pages.dev` hostname is only a candidate to test with AdSense. Acceptance and AdSense approval are not guaranteed.
- This folder contains no AdSense code, publisher IDs, ads.txt, affiliate links, analytics, or tracking scripts.
