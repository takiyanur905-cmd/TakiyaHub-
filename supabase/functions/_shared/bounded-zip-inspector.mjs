const LIMITS = Object.freeze({
  maxArchiveBytes: 50 * 1024 * 1024,
  maxEntries: 256,
  maxNameBytes: 240,
  maxEntryBytes: 20 * 1024 * 1024,
  maxTotalBytes: 80 * 1024 * 1024,
  maxCompressionRatio: 100,
});

const decoder = new TextDecoder("utf-8", { fatal: true });
const encoder = new TextEncoder();
const MAX_XML_DEPTH = 256;
const SIG = Object.freeze({ local: 0x04034b50, central: 0x02014b50, eocd: 0x06054b50 });

function fail(message) { throw new Error(`ZIP rejected: ${message}`); }
function u16(v, o) { if (o < 0 || o + 2 > v.byteLength) fail("truncated 16-bit field"); return v.getUint16(o, true); }
function u32(v, o) { if (o < 0 || o + 4 > v.byteLength) fail("truncated 32-bit field"); return v.getUint32(o, true); }
function eq(a, b) { return a.length === b.length && a.every((x, i) => x === b[i]); }
const CRC32_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let value = n;
    for (let bit = 0; bit < 8; bit++) {
      value = (value >>> 1) ^ ((value & 1) ? 0xedb88320 : 0);
    }
    table[n] = value >>> 0;
  }
  return table;
})();
function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc = CRC32_TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function safePath(name) {
  const parts = name.split("/");
  if (!name || name.includes("\\") || name.includes("\0") || name.startsWith("/") ||
      /^[a-zA-Z]:/.test(name) || parts.some((part, index) =>
        part === "." || part === ".." || (part === "" && index !== parts.length - 1) ||
        part.includes(":") || /[. ]$/.test(part) ||
        /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$/i.test(part.normalize("NFKC")))) {
    fail("unsafe archive path");
  }
  if (name.normalize("NFC") !== name) fail("non-canonical Unicode path");
  return name;
}
function validatePathTopology(records) {
  // Prevent extraction ambiguity across file/directory names and platforms
  // with case-insensitive path resolution (for example, "a" plus "a/b").
  const nodes = new Map();
  for (const record of records) {
    const directory = record.name.endsWith("/");
    const parts = record.name.split("/");
    if (directory) parts.pop();
    if (!parts.length || parts.some(part => !part)) fail("empty ZIP path component");
    if (directory && record.size !== 0) fail("directory entry contains file data");
    let original = "";
    let folded = "";
    for (let i = 0; i < parts.length; i++) {
      original = original ? `${original}/${parts[i]}` : parts[i];
      // Compatibility normalization plus upper/lower conversion catches multi-character
      // Unicode folds (for example sharp-s) missed by simple lowercase comparison.
      const keyPart = parts[i].normalize("NFKC").toUpperCase().toLowerCase().normalize("NFKC");
      folded = folded ? `${folded}/${keyPart}` : keyPart;
      const final = i === parts.length - 1;
      const kind = final && !directory ? "file" : "directory";
      const previous = nodes.get(folded);
      if (previous && previous.original !== original) {
        fail("case-colliding ZIP path component");
      }
      if (previous && previous.kind !== kind) {
        fail("file and directory ZIP paths conflict");
      }
      if (!previous) nodes.set(folded, { original, kind });
    }
  }
}

async function inflateRaw(bytes, expectedSize, maxEntryBytes) {
  if (typeof DecompressionStream !== "function") fail("deflate decompressor unavailable");
  if (!Number.isSafeInteger(expectedSize) || expectedSize < 0 || expectedSize > maxEntryBytes) {
    fail("declared decompressed size exceeds configured limit");
  }
  let stream;
  try {
    // Feed the existing archive view directly. Blob construction may copy the
    // compressed member into another backing store before decompression.
    const source = new ReadableStream({
      start(controller) {
        controller.enqueue(bytes);
        controller.close();
      },
    });
    stream = source.pipeThrough(new DecompressionStream("deflate-raw"));
  } catch { fail("unsupported or invalid deflate stream"); }
  const reader = stream.getReader();
  // Allocate once from the already-validated declared size. Writing chunks
  // directly avoids retaining chunk buffers and then allocating a second copy.
  const out = new Uint8Array(expectedSize);
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value.byteLength > expectedSize - total || value.byteLength > maxEntryBytes - total) {
        try { await reader.cancel("decompressed size limit exceeded"); } catch { /* preserve rejection */ }
        fail("decompressed entry exceeds declared or configured size");
      }
      out.set(value, total);
      total += value.byteLength;
    }
  } finally { reader.releaseLock(); }
  if (total !== expectedSize) fail("decompressed size mismatch");
  return out;
}
function assertWellFormedXml(xml) {
  // Bounded XML 1.0 well-formedness plus namespace constraint checking.
  // This is not an Office/EPUB schema validator.
  let i = 0;
  const stack = [];
  let roots = 0;
  const XML_NS = "http://www.w3.org/XML/1998/namespace";
  const XMLNS_NS = "http://www.w3.org/2000/xmlns/";
  const isSpace = c => c === " " || c === "\t" || c === "\r" || c === "\n";
  const namePattern = /[A-Za-z_][A-Za-z0-9_.:-]*/y;
  function name() {
    namePattern.lastIndex = i;
    const match = namePattern.exec(xml);
    if (!match) fail("malformed XML name");
    const parts = match[0].split(":");
    if (parts.length > 2 || parts.some(part => !/^[A-Za-z_][A-Za-z0-9_.-]*$/.test(part))) {
      fail("malformed XML name");
    }
    i += match[0].length;
    return match[0];
  }
  function entityValue(value) {
    return value.replace(/&([^;]+);/g, (_whole, token) => {
      if (token === "amp") return "&";
      if (token === "lt") return "<";
      if (token === "gt") return ">";
      if (token === "apos") return "'";
      if (token === "quot") return '"';
      const numeric = /^#(?:[0-9]+|x[0-9a-fA-F]+)$/.test(token);
      if (!numeric) fail("undeclared XML entity reference");
      const hex = token[1] === "x";
      const point = Number.parseInt(token.slice(hex ? 2 : 1), hex ? 16 : 10);
      if (!Number.isInteger(point) || point === 0 || point > 0x10ffff ||
          (point >= 0xd800 && point <= 0xdfff) || point === 0xfffe || point === 0xffff ||
          (point < 0x20 && ![0x9, 0xa, 0xd].includes(point))) {
        fail("invalid XML character reference");
      }
      return String.fromCodePoint(point);
    });
  }
  function readEntity() {
    const end = xml.indexOf(";", i + 1);
    if (end < 0 || end - i > 16) fail("malformed XML entity reference");
    entityValue(xml.slice(i, end + 1));
    i = end + 1;
  }
  function whitespace() { while (i < xml.length && isSpace(xml[i])) i++; }
  function splitQName(qname) {
    const parts = qname.split(":");
    return parts.length === 2 ? parts : ["", parts[0]];
  }
  function validateNamespaces(qname, attributes, parentNamespaces) {
    const namespaces = new Map(parentNamespaces);
    const declarations = [];
    for (const attr of attributes) {
      if (attr.name === "xmlns") declarations.push(["", attr.value]);
      else if (attr.name.startsWith("xmlns:")) declarations.push([attr.name.slice(6), attr.value]);
    }
    for (const [prefix, uri] of declarations) {
      if (prefix === "xmlns" || uri === XMLNS_NS ||
          (prefix === "xml" && uri !== XML_NS) ||
          (prefix !== "xml" && uri === XML_NS) ||
          (prefix !== "" && uri === "")) {
        fail("reserved or invalid XML namespace binding");
      }
      if (prefix === "xml" && uri !== XML_NS) fail("invalid xml namespace binding");
      if (prefix === "") namespaces.set("", uri);
      else namespaces.set(prefix, uri);
    }
    function resolveName(raw, isAttribute) {
      const [prefix, local] = splitQName(raw);
      if (prefix === "xmlns" && !isAttribute) fail("xmlns prefix is forbidden on elements");
      if (prefix === "xmlns" && isAttribute) return XMLNS_NS + local;
      if (!prefix) return isAttribute ? local : (namespaces.get("") || "") + "\u0000" + local;
      const uri = namespaces.get(prefix);
      if (!uri) fail("undeclared XML namespace prefix");
      return uri + "\u0000" + local;
    }
    resolveName(qname, false);
    const expanded = new Set();
    for (const attr of attributes) {
      const key = resolveName(attr.name, true);
      if (expanded.has(key)) fail("duplicate expanded XML attribute");
      expanded.add(key);
    }
    return namespaces;
  }

  if (xml.includes(String.fromCharCode(0xfffe)) || xml.includes(String.fromCharCode(0xffff))) fail("invalid XML character");
  if (/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(xml)) fail("invalid XML control character");
  while (i < xml.length) {
    if (xml.startsWith("<!--", i)) {
      const end = xml.indexOf("-->", i + 4);
      const comment = end < 0 ? "" : xml.slice(i + 4, end);
      if (end < 0 || comment.includes("--") || comment.endsWith("-")) fail("malformed XML comment");
      i = end + 3;
      continue;
    }
    if (xml.startsWith("<![CDATA[", i)) {
      if (!stack.length) fail("CDATA outside XML root");
      const end = xml.indexOf("]]>", i + 9);
      if (end < 0) fail("unterminated XML CDATA section");
      i = end + 3;
      continue;
    }
    if (xml.startsWith("<?", i)) {
      const end = xml.indexOf("?>", i + 2);
      if (end < 0) fail("unterminated XML processing instruction");
      const instruction = xml.slice(i + 2, end);
      const targetMatch = /^([A-Za-z_][A-Za-z0-9_.:-]*)([\s\S]*)$/.exec(instruction);
      const target = targetMatch?.[1];
      const data = targetMatch?.[2] ?? "";
      if (!target || (data && !isSpace(data[0]))) fail("invalid XML processing instruction");
      if (target.toLowerCase() === "xml") {
        const declaration = /^xml\s+version\s*=\s*(["'])1\.0\1(?:\s+encoding\s*=\s*(["'])UTF-8\2)?(?:\s+standalone\s*=\s*(["'])(?:yes|no)\3)?\s*$/.test(instruction);
        if (i !== 0 || !declaration) fail("invalid XML declaration");
      }
      i = end + 2;
      continue;
    }
    if (xml.startsWith("</", i)) {
      i += 2;
      const closing = name();
      whitespace();
      const current = stack.pop();
      if (xml[i++] !== ">" || !current || current.name !== closing) fail("mismatched XML closing element");
      continue;
    }
    if (xml.startsWith("<!", i)) fail("unsupported XML declaration");
    if (xml[i] === "<") {
      i++;
      const opening = name();
      const attrs = [];
      const rawNames = new Set();
      let selfClosing = false;
      while (i < xml.length) {
        const beforeSpace = i;
        whitespace();
        const hadSpace = i > beforeSpace;
        if (xml.startsWith("/>", i)) { i += 2; selfClosing = true; break; }
        if (xml[i] === ">") { i++; break; }
        if (!hadSpace) fail("malformed XML attribute separator");
        const attr = name();
        if (rawNames.has(attr)) fail("duplicate XML attribute");
        rawNames.add(attr);
        whitespace();
        if (xml[i++] !== "=") fail("malformed XML attribute");
        whitespace();
        const quote = xml[i++];
        if (quote !== '"' && quote !== "'") fail("unquoted XML attribute");
        const valueStart = i;
        while (i < xml.length && xml[i] !== quote) {
          if (xml[i] === "<") fail("invalid less-than in XML attribute");
          if (xml[i] === "&") readEntity();
          else i++;
        }
        if (xml[i++] !== quote) fail("unterminated XML attribute");
        attrs.push({ name: attr, value: entityValue(xml.slice(valueStart, i - 1)) });
      }
      if (!selfClosing && xml[i - 1] !== ">") fail("unterminated XML start element");
      const parentNamespaces = stack.length ? stack[stack.length - 1].namespaces : new Map([["xml", XML_NS]]);
      const namespaces = validateNamespaces(opening, attrs, parentNamespaces);
      if (!stack.length && ++roots > 1) fail("multiple XML root elements");
      if (!selfClosing) {
        if (stack.length >= MAX_XML_DEPTH) fail("XML nesting depth exceeds limit");
        stack.push({ name: opening, namespaces });
      }
      continue;
    }
    const start = i;
    while (i < xml.length && xml[i] !== "<") {
      if (xml[i] === "&") readEntity();
      else i++;
    }
    const text = xml.slice(start, i);
    if (text.includes("]]>")) fail("invalid XML text terminator");
    if (!stack.length && ![...text].every(isSpace)) fail("text outside XML root");
  }
  if (stack.length || roots !== 1) fail("incomplete XML document");
}
function xmlText(bytes) {
  let value;
  try { value = decoder.decode(bytes); } catch { fail("invalid UTF-8 XML"); }
  if (/<!DOCTYPE|<!ENTITY/i.test(value) || /(?:SYSTEM|PUBLIC)\s+["']/i.test(value)) fail("DTD or external entity is forbidden");
  if (/<(?:script|iframe|object|embed)\b/i.test(value)) fail("active XML payload is forbidden");
  assertWellFormedXml(value);
  return value;
}
function requireEntry(entries, name) {
  const value = entries.get(name);
  if (!value) fail(`required entry missing: ${name}`);
  return value;
}
function requireNoExternalRelationships(xml) {
  // External relationships are forbidden. Reject TargetMode attributes
  // altogether so entity references, mixed relationships, or unusual casing
  // cannot disguise an external target from this bounded lexical check.
  if (/<(?:[A-Za-z_][\w.-]*:)?Relationship\b[^>]*\bTargetMode\s*=/i.test(xml)) {
    fail("external package relationship is forbidden");
  }
}
function validateOfficeRootRelationship(xml, main) {
  // The package root must point to the actual main part. Merely having the
  // part in the ZIP is insufficient: consumers resolve it through this OPC
  // relationship. Match the exact relationship type and canonical target.
  const clean = xmlWithoutTrivia(xml);
  const officeType = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument";
  const relationships = [...clean.matchAll(/<(?:[A-Za-z_][A-Za-z0-9_.-]*:)?Relationship\b([^>]*)>/g)];
  const office = relationships.filter(([, attrs]) => {
    const type = /(?:^|\s)Type\s*=\s*(["'])(.*?)\1/.exec(attrs);
    return type?.[2] === officeType;
  });
  if (office.length !== 1) fail("Office package must have exactly one officeDocument relationship");
  const target = /(?:^|\s)Target\s*=\s*(["'])(.*?)\1/.exec(office[0][1]);
  if (!target || target[2] !== main) fail("Office package relationship does not target its main document");
}
function validateOffice(entries, kind) {
  const types = xmlText(requireEntry(entries, "[Content_Types].xml"));
  const rels = xmlText(requireEntry(entries, "_rels/.rels"));
  requireNoExternalRelationships(rels);
  requireNoExternalRelationships(types);
  if (rootElementLocalName(types) !== "Types" || rootElementLocalName(rels) !== "Relationships") {
    fail("invalid Office package root element");
  }
  const main = kind === "docx" ? "word/document.xml" : kind === "xlsx" ? "xl/workbook.xml" : "ppt/presentation.xml";
  validateOfficeRootRelationship(rels, main);
  const mainXml = xmlText(requireEntry(entries, main));
  const expectedRoot = kind === "docx" ? "document" : kind === "xlsx" ? "workbook" : "presentation";
  if (rootElementLocalName(mainXml) !== expectedRoot) fail("invalid Office main document root");
  const contentTypes = xmlWithoutTrivia(types);
  const expectedPart = "/" + main;
  const expectedType = kind === "docx" ? /wordprocessingml\.document\.main\+xml/i :
    kind === "xlsx" ? /spreadsheetml\.sheet\.main\+xml/i :
      /presentationml\.presentation\.main\+xml/i;
  const mainOverrides = [...contentTypes.matchAll(/<(?:[A-Za-z_][A-Za-z0-9_.-]*:)?Override\b([^>]*)>/g)].filter(([, attrs]) => {
    const part = /(?:^|\s)PartName\s*=\s*(["'])(.*?)\1/.exec(attrs);
    return part?.[2] === expectedPart;
  });
  if (mainOverrides.length !== 1) fail("Office package must have exactly one main-part content type override");
  const mainType = /(?:^|\s)ContentType\s*=\s*(["'])(.*?)\1/.exec(mainOverrides[0][1]);
  if (!expectedType.test(mainType?.[2] ?? "")) fail("unexpected Office package content type or main part name");
  if (/macroEnabled|vbaProject|activeX|oleObject/i.test(types) ||
      [...entries.keys()].some(n => /(^|\/)(vbaProject\.bin|activeX\/|embeddings\/)/i.test(n))) {
    fail("macro, ActiveX, or embedded OLE content is forbidden");
  }
  for (const [name, bytes] of entries) {
    if (name.endsWith(".rels")) requireNoExternalRelationships(xmlText(bytes));
  }
}
function validateEpub(entries, records, methodByName) {
  // Central-directory order is attacker-controlled metadata and is not the
  // physical order of local file records. EPUB requires mimetype to be first
  // in the local-file sequence, so compare validated local-header offsets.
  const firstLocal = [...records].sort((a, b) => a.localOffset - b.localOffset)[0];
  if (!firstLocal || firstLocal.name !== "mimetype" ||
      methodByName.get("mimetype") !== 0) {
    fail("EPUB mimetype must be the first stored entry");
  }
  if (decoder.decode(requireEntry(entries, "mimetype")) !== "application/epub+zip") fail("invalid EPUB mimetype");
  const container = xmlText(requireEntry(entries, "META-INF/container.xml"));
  if (rootElementLocalName(container) !== "container") fail("invalid EPUB container root");
  const match = xmlWithoutTrivia(container).match(/<rootfile\b[^>]*\bfull-path=["']([^"']+)["']/i);
  if (!match) fail("EPUB package document is missing");
  // EPUB full-path is a URI path, not a raw ZIP member name. Decode it
  // before path validation and lookup so percent-encoded traversal, separators,
  // or platform-specific path characters cannot bypass safePath().
  let decodedPackagePath;
  try { decodedPackagePath = decodeURIComponent(match[1]); }
  catch { fail("invalid EPUB package document URI"); }
  if (decodedPackagePath.includes("?") || decodedPackagePath.includes("#")) {
    fail("EPUB package document URI must not contain query or fragment");
  }
  const packagePath = safePath(decodedPackagePath);
  const pkg = xmlText(requireEntry(entries, packagePath));
  if (rootElementLocalName(pkg) !== "package") fail("invalid EPUB package document");
  for (const name of entries.keys()) {
    if (/META-INF\/encryption\.xml$/i.test(name)) fail("encrypted EPUB resources are forbidden");
  }
}

function xmlWithoutTrivia(xml) {
  // Package markers must come from markup, not comments, PIs, or CDATA.
  return xml.replace(/<!--[\s\S]*?-->/g, "")
    .replace(/<\?[\s\S]*?\?>/g, "")
    .replace(/<!\[CDATA\[[\s\S]*?\]\]>/g, "");
}
function rootElementLocalName(xml) {
  const clean = xmlWithoutTrivia(xml);
  const match = /^\s*<([A-Za-z_][A-Za-z0-9_.:-]*)(?=[\s/>])/.exec(clean);
  if (!match) fail("required XML root element is missing");
  return match[1].split(":").pop();
}

function normalizeLimits(customLimits) {
  if (customLimits === null || typeof customLimits !== "object" || Array.isArray(customLimits)) {
    fail("invalid custom limits");
  }
  const allowed = new Set(Object.keys(LIMITS));
  for (const key of Object.keys(customLimits)) {
    if (!allowed.has(key)) fail("unknown custom limit");
  }
  const limits = { ...LIMITS, ...customLimits };
  for (const key of ["maxArchiveBytes", "maxEntries", "maxNameBytes", "maxEntryBytes", "maxTotalBytes"]) {
    if (!Number.isSafeInteger(limits[key]) || limits[key] < 1) fail(`invalid limit: ${key}`);
    // Callers may tighten a parser bound, but must never raise the compiled
    // security ceiling for untrusted archive processing.
    if (limits[key] > LIMITS[key]) fail(`limit exceeds hard ceiling: ${key}`);
  }
  if (!Number.isFinite(limits.maxCompressionRatio) || limits.maxCompressionRatio <= 0 ||
      limits.maxCompressionRatio > LIMITS.maxCompressionRatio) {
    fail("invalid or excessive compression ratio limit");
  }
  return limits;
}

export async function inspectZipContainer(input, kind, customLimits = {}) {
  const limits = normalizeLimits(customLimits);
  if (!["docx", "xlsx", "pptx", "epub"].includes(kind)) fail("unsupported container family");
  if (!(input instanceof Uint8Array) && !(input instanceof ArrayBuffer)) fail("invalid archive input");
  const bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
  if (bytes.byteLength < 22 || bytes.byteLength > limits.maxArchiveBytes) fail("archive size outside limits");
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const start = Math.max(0, bytes.byteLength - 22 - 65535);
  let eocd = -1;
  for (let p = bytes.byteLength - 22; p >= start; p--) {
    if (u32(view, p) === SIG.eocd && p + 22 + u16(view, p + 20) === bytes.byteLength) { eocd = p; break; }
  }
  if (eocd < 0) fail("end-of-central-directory not found");
  const disk = u16(view, eocd + 4), cdDisk = u16(view, eocd + 6);
  const diskCount = u16(view, eocd + 8), count = u16(view, eocd + 10);
  const cdSize = u32(view, eocd + 12), cdOffset = u32(view, eocd + 16);
  if (disk || cdDisk || diskCount !== count || count < 1 || count > limits.maxEntries) fail("multi-disk or excessive entry count");
  if (count === 0xffff || cdSize === 0xffffffff || cdOffset === 0xffffffff) fail("ZIP64 is not supported");
  if (cdOffset + cdSize !== eocd) fail("central directory bounds are inconsistent");

  const records = [];
  const names = new Set();
  let pos = cdOffset, total = 0;
  for (let i = 0; i < count; i++) {
    if (u32(view, pos) !== SIG.central) fail("invalid central-directory record");
    const flags = u16(view, pos + 8), method = u16(view, pos + 10);
    const crc = u32(view, pos + 16), compressed = u32(view, pos + 20), size = u32(view, pos + 24);
    const nameLen = u16(view, pos + 28), extraLen = u16(view, pos + 30), commentLen = u16(view, pos + 32);
    const diskStart = u16(view, pos + 34), external = u32(view, pos + 38), localOffset = u32(view, pos + 42);
    const end = pos + 46 + nameLen + extraLen + commentLen;
    if (end > eocd || !nameLen || nameLen > limits.maxNameBytes) fail("invalid central-directory lengths");
    if (extraLen !== 0) fail("ZIP extra fields are not accepted");
    if (flags & 1 || flags & 0x40 || flags & 0x2000) fail("encrypted entries are forbidden");
    if (flags & 8) fail("data descriptors are forbidden");
    if (flags & ~0x0806) fail("unsupported general-purpose ZIP flags");
    if (method !== 0 && method !== 8) fail("unsupported compression method");
    if (method === 0 && (flags & 0x0006)) {
      fail("deflate compression options are invalid for stored entries");
    }
    if (diskStart !== 0 || compressed === 0xffffffff || size === 0xffffffff || localOffset === 0xffffffff) fail("split or ZIP64 entry");
    const nameBytes = bytes.subarray(pos + 46, pos + 46 + nameLen);
    let name;
    try { name = decoder.decode(nameBytes); } catch { fail("invalid UTF-8 filename"); }
    // ZIP names without the UTF-8 flag are interpreted using a legacy code
    // page by many extractors. Reject non-ASCII bytes unless bit 11 explicitly
    // declares UTF-8, preventing parser/extractor filename disagreement.
    if (nameBytes.some(byte => byte > 0x7f) && !(flags & 0x0800)) {
      fail("non-ASCII ZIP filename is missing the UTF-8 flag");
    }
    name = safePath(name);
    const folded = name.toLocaleLowerCase("en-US");
    if (names.has(folded)) fail("duplicate normalized or case-colliding path");
    names.add(folded);
    const unixMode = external >>> 16;
    if (((unixMode & 0xf000) === 0xa000) || ((unixMode & 0xf000) !== 0 && (unixMode & 0xf000) !== 0x8000 && (unixMode & 0xf000) !== 0x4000)) {
      fail("symlink or special file entry is forbidden");
    }
    const unixType = unixMode & 0xf000;
    const directoryName = name.endsWith("/");
    // DOS/FAT and NTFS producers store directory metadata in the low byte
    // of external attributes. Do not let that disagree with the ZIP path.
    const hostSystem = u16(view, pos + 4) >>> 8;
    const dosDirectory = (external & 0x10) !== 0;
    if ((hostSystem === 0 || hostSystem === 10) && dosDirectory && !directoryName) {
      fail("ZIP filename and DOS directory attribute disagree");
    }
    // Directory records are metadata only; reject extractor-specific payload ambiguity.
    if (directoryName && (method !== 0 || compressed !== 0 || size !== 0 || crc !== 0)) {
      fail("directory entry must not contain compressed data");
    }
    if ((unixType === 0x4000 && !directoryName) || (unixType === 0x8000 && directoryName)) {
      fail("ZIP filename and Unix file type disagree");
    }
    if (size > limits.maxEntryBytes || compressed > limits.maxArchiveBytes) fail("entry exceeds size limit");
    if (size > 0 && (compressed === 0 || size / compressed > limits.maxCompressionRatio)) fail("compression ratio exceeds limit");
    total += size;
    if (total > limits.maxTotalBytes) fail("total decompressed size exceeds limit");
    records.push({ name, flags, method, crc, compressed, size, localOffset, nameBytes });
    pos = end;
  }
  if (pos !== eocd) fail("central-directory entry count or size mismatch");
  validatePathTopology(records);

  const ranges = [];
  for (const r of records) {
    const p = r.localOffset;
    if (u32(view, p) !== SIG.local) fail("invalid local file header");
    const flags = u16(view, p + 6), method = u16(view, p + 8);
    const crc = u32(view, p + 14), compressed = u32(view, p + 18), size = u32(view, p + 22);
    const nameLen = u16(view, p + 26), extraLen = u16(view, p + 28);
    const dataStart = p + 30 + nameLen + extraLen, dataEnd = dataStart + r.compressed;
    if (extraLen !== 0) fail("local ZIP extra fields are not accepted");
    if (flags !== r.flags || method !== r.method || crc !== r.crc || compressed !== r.compressed || size !== r.size) fail("local and central headers disagree");
    if (nameLen !== r.nameBytes.length || !eq(bytes.subarray(p + 30, p + 30 + nameLen), r.nameBytes)) fail("local and central names disagree");
    if (dataStart < 0 || dataEnd > cdOffset) fail("entry data overlaps central directory");
    ranges.push([p, dataEnd]);
    r.dataStart = dataStart;
  }
  ranges.sort((a,b) => a[0]-b[0]);
  // Accept only a canonical contiguous local-record region. Unreferenced
  // prefixes, gaps, and hidden records are rejected rather than ignored.
  if (!ranges.length || ranges[0][0] !== 0) fail("unreferenced data before local entries");
  for (let i=1;i<ranges.length;i++) {
    if (ranges[i][0] < ranges[i-1][1]) fail("overlapping local entries");
    if (ranges[i][0] !== ranges[i-1][1]) fail("unreferenced data between local entries");
  }
  if (ranges[ranges.length-1][1] !== cdOffset) fail("unreferenced data before central directory");

  const entries = new Map(), methodByName = new Map();
  for (const r of records) {
    const compressedBytes = bytes.subarray(r.dataStart, r.dataStart + r.compressed);
    // Stored members already occupy the archive input buffer; retain a bounded
    // view instead of allocating a second copy of every uncompressed member.
    const plain = r.method === 0 ? compressedBytes : await inflateRaw(compressedBytes, r.size, limits.maxEntryBytes);
    if (plain.byteLength !== r.size || crc32(plain) !== r.crc) fail("entry CRC or uncompressed size mismatch");
    entries.set(r.name, plain);
    methodByName.set(r.name, r.method);
  }
  if (kind === "docx" || kind === "xlsx" || kind === "pptx") validateOffice(entries, kind);
  else if (kind === "epub") validateEpub(entries, records, methodByName);
  else fail("unsupported container family");
  return { kind, entries: entries.size, uncompressedBytes: total };
}

export { LIMITS as ZIP_INSPECTOR_LIMITS };
