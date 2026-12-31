# Public deployment-path audit — 29 December 2026

## Scope and source revision

Read-only review of the GitHub Pages workflow on `main`, the Cloudflare standalone package deployment instructions, and the public-content packaging workflows on PR #159. Source reviewed on PR head `d7cc9826f01eef43f85bde7d4366a7b8204e1d68` (before this audit document was committed).

## Verified GitHub Pages path

The repository README on `main` identifies the existing public URL as `https://takiyanur905-cmd.github.io/TakiyaHub-/` and says it is deployed from `main`.

The `.github/workflows/deploy-pages.yml` workflow on `main`:
- triggers on pushes to `main` and manual dispatch;
- checks out the repository;
- creates `_site`;
- copies only `index.html`, `app.js`, `navigation.js`, and `config.js` into `_site`;
- validates that exact four-file artifact with `scripts/check-pages-artifact.js`;
- uploads and deploys that artifact to GitHub Pages.

The validator confirms the artifact must contain exactly those four files and checks that the browser config points to the canonical Supabase project and contains a publishable key, while rejecting service-role/secret markers.

Therefore, the root-level `privacy.html`, `terms.html`, `affiliate-disclosure.html`, and `contact.html` are **not included in the artifact produced by this workflow**. This is a workflow/source conclusion, not a live HTTP check of the current deployed host.

## Verified standalone Cloudflare package path

`cloudflare-public-site/DEPLOYMENT-README.md` specifies a separate Cloudflare Pages project with:
- root directory `cloudflare-public-site`;
- no framework preset;
- empty build command;
- output directory `.`;
- manual Direct Upload as the described initial deployment option.

It explicitly says not to create or deploy the project until the owner approves publication and the hostname. It also warns that a Direct Upload project cannot later be converted to Git integration.

The PR's `.github/workflows/package-public-site.yml` is a packaging workflow only: it validates the standalone folder, checks the expected 16 files, creates a ZIP and uploads a temporary Actions artifact. It does **not** deploy to Cloudflare or connect an account.

The PR's `.github/workflows/public-content.yml` runs source checks for matching pull-request/push path changes. Its presence does not itself deploy anything.

## Resolution of the earlier source-copy question

The two page sets have different roles:
- GitHub Pages workflow: current Marketplace application shell, deployed from `main` as a four-file artifact.
- Cloudflare folder: separate public information/content site prepared for a future, separately approved deployment.

The four root information pages compared in the earlier parity audit are not part of the GitHub Pages artifact according to the workflow. The standalone Cloudflare copies are the candidate public information pages for the future separate site. The earlier differences between the root and Cloudflare versions do not justify overwriting either copy; they are separate source sets and the root copies are currently outside the Pages artifact.

## Outstanding limits and release gates

- No GitHub Pages live settings endpoint was verified through the available read-only interface.
- No deployed HTTP response, DNS, browser rendering, Cloudflare account/project, custom domain, or production routing was tested.
- No Cloudflare deployment is configured or authorized by this audit.
- Final hostname, legal operator, contact-channel monitoring, Privacy/Terms legal review, processor/retention inventory, canonical URLs and sitemap remain unresolved.
- The public-content workflow and package workflow have no demonstrated successful run for the exact reviewed head in this audit; check the exact commit's Actions records before claiming CI success.
- No AdSense or affiliate account, application, approval, tracking or revenue is established.

## Decision

Do not synchronize root and Cloudflare page copies as if they were one deployment. Preserve the separate architecture: Marketplace application on GitHub Pages; standalone public information package as a future Cloudflare Pages deployment after explicit owner approval and completion of release gates. PR #159 remains Draft, open and unmerged.
