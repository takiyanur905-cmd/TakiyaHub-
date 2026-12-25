# Affiliate marketing readiness — Batch 5

## Current state
- No affiliate programme has been selected or connected.
- The public Affiliate Disclosure page states that no affiliate links are currently active.
- The Admin registry can record a partner's application/approval, exact destination host, approved URL and disclosure text.
- The database forces `is_enabled=false`; the public view returns only approved-and-enabled records and therefore remains empty.
- No affiliate redirect, click counter, click-event table, user-level tracking or conversion tracking is implemented.
- Any future link must be HTTPS, match the exact partner host, be recorded only after programme approval and remain unpublished until a separate release.
- Every future link must use `rel="sponsored nofollow noopener"` and show a clear commission disclosure close to the recommendation/link.

## Disclosure standard
The disclosure should say in plain language that TakiyaHub may earn a commission if a visitor buys through the link. A generic label such as “affiliate link” alone may not explain the financial relationship. Keep the disclosure visible beside the recommendation and link; do not hide it only in a footer or separate legal page.

FTC guidance gives an example such as “I get commissions for purchases made through links in this post” and says the disclosure should be clear, conspicuous and close to the link. This is a useful transparency baseline; local law and each affiliate programme's terms may impose additional requirements.

## Before activation
1. Owner selects the specific affiliate programme and confirms that TakiyaHub is eligible.
2. Owner creates/approves the partner account and supplies the real destination host, exact affiliate URL and any required programme-specific statement.
3. Review the partner's rules on brand bidding, link cloaking, coupons, paid search, social media, email, content claims, traffic sources and attribution.
4. Review the product recommendation for factual accuracy; disclose free samples, paid placements or other material relationships as well as commissions.
5. Add the link only after approval, place a clear disclosure beside it, and set `rel="sponsored nofollow noopener"`.
6. Update the Privacy Policy if the partner uses cookies or attribution technology; do not add first-party click tracking without separate privacy review and owner approval.
7. Run a link destination/host test, mobile disclosure test and partner-policy compliance review.
8. Obtain separate owner approval before publishing any link or adding any tracking.

## Official guidance
- FTC: Affiliate or network marketing disclosures — https://www.ftc.gov/business-guidance/resources/ftcs-endorsement-guides-what-people-are-asking
- Amazon Associates disclosure requirements (only if Amazon is later selected) — https://affiliate-program.amazon.com/help/node/topic/GPXFHVYZMTGPUMPE

## Release boundary
This batch prepares a generic partner registry and disclosure controls only. It does not choose an affiliate programme, create an account, publish a link, track clicks, or generate commission revenue. Do not describe partner approval or affiliate income as complete until the actual programme is approved and a separately approved link is live.
