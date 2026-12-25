# Digital product ZIP archive acceptance policy

Status: design gate only. DOCX, XLSX, PPTX, EPUB, generic ZIP, and every other ZIP-based container remain rejected by the trusted validator until implementation and adversarial runtime evidence satisfy this policy.

## Supported container families

- DOCX: non-macro Word Open XML only.
- XLSX: non-macro Excel Open XML only.
- PPTX: non-macro PowerPoint Open XML only.
- EPUB: EPUB 3 package structure only, with the required uncompressed `mimetype` entry at the beginning of the archive.
- Macro-enabled Office formats, legacy OLE containers, generic ZIP uploads, nested archives, and encrypted EPUB/Office content are not accepted.

## ZIP structural gate

A future parser must inspect the End of Central Directory and every central-directory/local-file-header pair before extracting any entry. It must reject:

- ZIP64, multi-disk archives, malformed or overlapping central directories, truncated records, inconsistent local and central headers, unsupported compression methods, and encrypted entries.
- Data descriptors unless their boundaries and sizes are independently validated without ambiguous scanning.
- Absolute paths, drive-letter paths, backslashes, NUL bytes, dot segments, path traversal, symbolic links, special files, and duplicate normalized paths (including case-folded collisions).
- Excessive entry counts, oversized names/metadata, oversized per-entry output, excessive aggregate uncompressed output, and excessive decompression ratio.
- Any archive whose declared compressed/uncompressed sizes, offsets, CRC values, or actual bounded decompression results disagree.
- Nested archives and embedded executable/active-content payloads.

The implementation must enforce limits before decompression and during streaming decompression. It must never call an unbounded whole-archive extraction API on seller-controlled bytes.

## Format-specific content gate

- DOCX must contain the required `[Content_Types].xml`, package relationships, and `word/document.xml`; content types and relationships must identify a non-macro Word document. Reject external relationships and macro/ActiveX/OLE payloads.
- XLSX must contain the required workbook, workbook relationships, and content-types declarations; reject macro-enabled types, external relationships, embedded OLE/ActiveX, and unexpected executable content.
- PPTX must contain the required presentation, presentation relationships, and content-types declarations; reject macro-enabled types, external relationships, embedded OLE/ActiveX, and unexpected executable content.
- EPUB must contain a valid first, stored `mimetype` entry whose exact bytes are `application/epub+zip`, a valid `META-INF/container.xml`, and a package document referenced by the container. Reject encrypted resources and external references that escape the publication package.
- XML parsing must disable DTDs and external entities. Malformed XML, duplicate critical entries, unexpected content types, and unresolved required relationships must fail closed.

## Evidence required before enabling a format

1. Unit fixtures for valid minimal files in each supported family.
2. Adversarial fixtures for ZIP64, encryption, traversal, duplicate paths, symlinks, malformed headers, forged sizes/CRC, overlapping offsets, decompression bombs, excessive entry counts, nested archives, malformed XML, external relationships, macros, and embedded active content.
3. Runtime tests proving the Edge Function rejects each adversarial fixture and accepts only the minimal valid fixtures.
4. Resource-limit tests proving memory and decompression output remain bounded at the maximum supported file size.
5. Exact-head CI success and independent security review of the parser and format-specific rules.

## Release boundary

Until all evidence above exists, ZIP-based office/EPUB files remain rejected. This policy does not authorize deployment, migration, live Storage changes, or activation of buyer downloads.

**No malware-free claim:** structural validation and content-type checks are not antivirus scanning and do not prove a file is malware-free.
