import { inspectZipContainer } from "./bounded-zip-inspector.mjs";

// These tests execute under stock Deno in CI. They do not emulate Supabase Edge
// isolation, deployment quotas, or production memory accounting.

const encoder = new TextEncoder();
function assertEquals(actual: unknown, expected: unknown) { if (actual !== expected) throw new Error(`Expected ${expected}, got ${actual}`); }
async function assertRejects(run: () => Promise<unknown>) { let rejected = false; try { await run(); } catch { rejected = true; } if (!rejected) throw new Error("Expected promise to reject"); }
function crc32(bytes: Uint8Array) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function put16(v: DataView, o: number, n: number) { v.setUint16(o, n, true); }
function put32(v: DataView, o: number, n: number) { v.setUint32(o, n >>> 0, true); }
function makeZip(items: Array<{name:string;data:string;compressed?:Uint8Array;method?:number;declaredSize?:number}>) {
  const locals: Uint8Array[] = [], centrals: Uint8Array[] = [];
  let offset = 0;
  for (const item of items) {
    const name = encoder.encode(item.name), data = encoder.encode(item.data), crc = crc32(data);
    const compressed = item.compressed ?? data, method = item.method ?? 0;
    const local = new Uint8Array(30 + name.length + compressed.length), lv = new DataView(local.buffer);
    put32(lv,0,0x04034b50); put16(lv,4,20); put16(lv,8,method); put16(lv,26,name.length);
    put32(lv,14,crc); put32(lv,18,compressed.length); put32(lv,22,item.declaredSize ?? data.length);
    local.set(name,30); local.set(compressed,30+name.length); locals.push(local);
    const central = new Uint8Array(46+name.length), cv = new DataView(central.buffer);
    put32(cv,0,0x02014b50); put16(cv,4,0x0314); put16(cv,6,20); put16(cv,10,method); put16(cv,28,name.length);
    put32(cv,16,crc); put32(cv,20,compressed.length); put32(cv,24,item.declaredSize ?? data.length); put32(cv,42,offset);
    central.set(name,46); centrals.push(central); offset += local.length;
  }
  const cdSize = centrals.reduce((n,b)=>n+b.length,0), end = new Uint8Array(22), ev = new DataView(end.buffer);
  put32(ev,0,0x06054b50); put16(ev,8,items.length); put16(ev,10,items.length);
  put32(ev,12,cdSize); put32(ev,16,offset);
  const parts = [...locals,...centrals,end], out = new Uint8Array(parts.reduce((n,b)=>n+b.length,0));
  let at=0; for (const part of parts) { out.set(part,at); at+=part.length; }
  return out;
}
const minimalDocx = () => makeZip([
  {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
  {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
  {name:"word/document.xml",data:"<document/>"},
]);

Deno.test("Deno runtime accepts a minimal DOCX within tightened memory limits", async () => {
  const result = await inspectZipContainer(minimalDocx(), "docx", {
    maxArchiveBytes: 20 * 1024 * 1024, maxEntries: 128, maxNameBytes: 240,
    maxEntryBytes: 8 * 1024 * 1024, maxTotalBytes: 20 * 1024 * 1024,
    maxCompressionRatio: 50,
  });
  assertEquals(result.kind, "docx");
  assertEquals(result.entries, 3);
});
Deno.test("Deno runtime rejects malformed archive bytes", async () => {
  await assertRejects(() => inspectZipContainer(new Uint8Array([1,2,3]), "docx"));
});
Deno.test("Deno runtime refuses attempts to raise parser hard ceilings", async () => {
  await assertRejects(() => inspectZipContainer(minimalDocx(), "docx", {maxTotalBytes: 81 * 1024 * 1024}));
});

Deno.test("Deno runtime rejects path traversal entries", async () => {
  const archive = makeZip([
    {name:"../escape.txt",data:"x"},
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});
Deno.test("Deno runtime rejects encrypted ZIP entries", async () => {
  const archive = minimalDocx();
  const view = new DataView(archive.buffer);
  const eocd = archive.length - 22;
  const central = view.getUint32(eocd + 16, true);
  // Set encryption bit in both local and central headers for first entry.
  view.setUint16(6, 1, true);
  view.setUint16(central + 8, 1, true);
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});
Deno.test("Deno runtime rejects ZIP64 sentinel metadata", async () => {
  const archive = minimalDocx();
  const view = new DataView(archive.buffer);
  const eocd = archive.length - 22;
  view.setUint16(eocd + 10, 0xffff, true);
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});

Deno.test("Deno runtime rejects duplicate archive paths", async () => {
  const duplicate = makeZip([
    {name:"same.txt",data:"first"},
    {name:"same.txt",data:"second"},
  ]);
  await assertRejects(() => inspectZipContainer(duplicate, "docx"));
});
Deno.test("Deno runtime rejects entry CRC corruption", async () => {
  const archive = minimalDocx();
  const view = new DataView(archive.buffer);
  const nameLength = view.getUint16(26, true);
  archive[30 + nameLength] ^= 0x01;
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});
Deno.test("Deno runtime rejects Unix symbolic-link entries", async () => {
  const archive = minimalDocx();
  const view = new DataView(archive.buffer);
  const eocd = archive.length - 22;
  const central = view.getUint32(eocd + 16, true);
  view.setUint32(central + 38, 0xa0000000, true);
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});

async function deflateRaw(value: string): Promise<Uint8Array> {
  const stream = new Blob([encoder.encode(value)]).stream()
    .pipeThrough(new CompressionStream("deflate-raw"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
Deno.test("Deno runtime inflates a real raw-DEFLATE DOCX member without Blob input copies", async () => {
  const main = "<document><body><p>bounded raw deflate</p></body></document>";
  const archive = makeZip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:main,compressed:await deflateRaw(main),method:8},
  ]);
  const result = await inspectZipContainer(archive, "docx", {
    maxArchiveBytes:20*1024*1024,maxEntries:128,maxNameBytes:240,
    maxEntryBytes:8*1024*1024,maxTotalBytes:20*1024*1024,maxCompressionRatio:50,
  });
  assertEquals(result.entries,3);
});

Deno.test("Deno runtime rejects a high-ratio DEFLATE member before inflating it", async () => {
  const repeated = "A".repeat(8192);
  const compressed = await deflateRaw(repeated);
  const archive = makeZip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:repeated,compressed,method:8},
  ]);
  await assertRejects(() => inspectZipContainer(archive, "docx", {maxCompressionRatio:50}));
});

Deno.test("Deno runtime cancels DEFLATE output that exceeds the declared uncompressed size", async () => {
  const actual = "<document>" + "A".repeat(8192) + "</document>";
  const compressed = await deflateRaw(actual);
  const archive = makeZip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:actual,compressed,method:8,declaredSize:128},
  ]);
  await assertRejects(() => inspectZipContainer(archive, "docx", {maxCompressionRatio:50}));
});

Deno.test("Deno runtime rejects truncated raw-DEFLATE streams", async () => {
  const main = "<document><body>truncated stream</body></document>";
  const complete = await deflateRaw(main);
  const truncated = complete.slice(0, complete.length - 1);
  const archive = makeZip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:main,compressed:truncated,method:8},
  ]);
  await assertRejects(() => inspectZipContainer(archive, "docx"));
});

Deno.test("Deno runtime enforces aggregate uncompressed bytes before member inflation", async () => {
  const archive = makeZip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
    {name:"custom/extra.xml",data:"X".repeat(128)},
  ]);
  await assertRejects(() => inspectZipContainer(archive, "docx", {maxTotalBytes:400}));
});
