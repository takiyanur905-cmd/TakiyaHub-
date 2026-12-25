# Digital product file validation review — 2026-12-25

## Scope

Independent source review of the draft validator added for PR #110. This review is limited to the seller-upload byte-signature classifier and its unit tests. It does not certify the complete upload, Storage, entitlement, or download lifecycle.

## Finding addressed

The original ISO-BMFF ftyp handling selected audio/mp4 or video/mp4 from the seller-declared MIME value. The same bytes therefore passed either classification when paired with the corresponding declaration. This did not establish the media type from the file itself.

The follow-up classifies MP4 from the ftyp major/compatible brands, accepts audio only when an M4A-family brand is present, rejects mixed audio/video branding, and rejects malformed or truncated ftyp boxes. Unit tests cover mismatched declarations, mixed brands, and malformed sizes.

## Remaining limitations

- ISO-BMFF brand inspection is a conservative type classifier, not a full MP4 parser or media decoder.
- A valid signature/brand does not prove a file is safe, non-malicious, or free of active content.
- PDF, image, and MPEG checks remain signature-level checks; they are not malware scanning or full structural validation.
- ZIP-based Office/EPUB formats remain rejected until the separate archive parser and adversarial test policy is implemented.
- The hosted Supabase Storage/Edge Function integration gate and independent review of the complete upload lifecycle remain outstanding.

## Release boundary

Keep seller upload and buyer transfer disabled. Run this branch's CI before treating the MP4 classification correction as verified. Do not merge, deploy, apply migrations, mutate hosted Storage, or activate digital delivery based on this review.
