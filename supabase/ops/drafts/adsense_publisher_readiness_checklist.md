# AdSense publisher readiness — Batch 4

## Current verified position
- Google lists Bangladesh as an AdSense sign-up country/territory.
- AdSense eligibility requires the applicant to be at least 18, own the site/content, publish high-quality original content and comply with the Program Policies. Approval is Google's decision and is not guaranteed.
- The site currently has original About, Privacy, Terms, Contact and Editorial Policy pages plus three marketplace safety guides. These improve publisher information and original content, but do not guarantee approval; the owner should continue publishing useful original content.
- The public pages contain explicit placeholders for the legal operator, business address and support email. Those must be replaced with the real owner information before applying.
- The Admin readiness registry can record a real publisher ID and review/CMP status. It cannot enable ads.
- `ADSENSE_ENABLED=false`, `ADSENSE_PUBLISHER_ID=null`, `ADSENSE_CONSENT_READY=false`, `ADSENSE_SITE_APPROVED=false`.
- Database checks force `ads_enabled=false` and all reserved placements `is_enabled=false`.
- No AdSense script, publisher ID, ads.txt file, impression tracker, click tracker or third-party ad request is shipped.

## Google policy points to preserve
1. **Eligibility and original content:** publish useful, original content with clear navigation; pass Google's site review before serving ads.
2. **Privacy disclosures:** before ads are activated, update the Privacy Policy to accurately disclose Google's/third-party data collection and use, cookies, web beacons, IP addresses and identifiers.
3. **Consent:** for personalised ads in the EEA, UK and Switzerland, Google requires a Google-certified CMP integrated with the IAB Transparency and Consent Framework. A custom banner alone is not a substitute.
4. **ads.txt:** Google describes ads.txt as highly recommended, not mandatory. Create the real root-level file only after the owner has a Publisher ID; never publish a placeholder ID.
5. **Invalid traffic:** never click your own ads, ask users to click, reward clicks/views, use bots, or buy low-quality traffic. Keep ads visually distinct from navigation and editorial content.
6. **Disclosure:** clearly label advertisements and sponsored content. Affiliate links must have an appropriate disclosure.

## Before enabling any ad
- Owner fills the legal operator name, address and working support email on the public pages.
- Owner creates/owns an AdSense account, supplies the actual `pub-XXXXXXXXXXXXXXXX` ID and submits the site.
- Google approves the site; status is recorded accurately.
- Select and integrate the appropriate Google-certified CMP for the intended audience and regions.
- Add the exact ads.txt seller line supplied by AdSense at the site root; verify that Google's crawler can read it.
- Add approved ad units only in the reserved placements and validate mobile/desktop layout, accidental-click risk and page speed.
- Obtain separate owner approval before any publisher ID, third-party script, consent provider or live ad serving is enabled.

## Official Google references
- Eligibility: https://support.google.com/adsense/answer/9724
- AdSense availability (includes Bangladesh): https://support.google.com/adsense/answer/13402307
- Publisher policies and privacy disclosures: https://support.google.com/adsense/answer/10502938
- Ads.txt guide: https://support.google.com/adsense/answer/12171612
- Certified CMP requirements for EEA/UK/Switzerland: https://support.google.com/adsense/answer/13554116
- Program policies: https://support.google.com/adsense/answer/48182
- Invalid traffic: https://support.google.com/adsense/answer/16737

## Release boundary
This batch is publisher-readiness work only. It does not connect an AdSense account, publish ads.txt, load ad tags, collect consent for ad purposes, track impressions/clicks, or generate ad revenue. Keep all flags and database checks disabled until the owner separately approves the external setup and the release checklist passes.
