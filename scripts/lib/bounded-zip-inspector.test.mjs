import test from "node:test";
import assert from "node:assert/strict";
import { inspectZipContainer } from "./bounded-zip-inspector.mjs";

const encoder = new TextEncoder();
function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) {
    crc ^= byte;
    for (let i=0;i<8;i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function put16(v,o,n){v.setUint16(o,n,true);}
function put32(v,o,n){v.setUint32(o,n>>>0,true);}
function zip(items, opts={}) {
  const locals=[], centrals=[];
  let offset=0;
  for (const item of items) {
    const name=encoder.encode(item.name), data=encoder.encode(item.data);
    const flags=item.flags??0, method=item.method??0, crc=crc32(data);
    const compressed=item.compressed??data;
    const local=new Uint8Array(30+name.length+compressed.length);
    const lv=new DataView(local.buffer);
    put32(lv,0,0x04034b50); put16(lv,4,20); put16(lv,6,flags); put16(lv,8,method);
    put32(lv,14,item.crc??crc); put32(lv,18,compressed.length); put32(lv,22,item.declaredSize??data.length);
    put16(lv,26,name.length); local.set(name,30); local.set(compressed,30+name.length);
    locals.push(local);
    const central=new Uint8Array(46+name.length);
    const cv=new DataView(central.buffer);
    put32(cv,0,0x02014b50); put16(cv,4,item.madeBy??0x0314); put16(cv,6,20); put16(cv,8,flags); put16(cv,10,method);
    put32(cv,16,item.crc??crc); put32(cv,20,compressed.length); put32(cv,24,item.declaredSize??data.length);
    put16(cv,28,name.length); put32(cv,38,item.external??0); put32(cv,42,offset);
    central.set(name,46); centrals.push(central); offset+=local.length;
  }
  const cdSize=centrals.reduce((n,b)=>n+b.length,0);
  const end=new Uint8Array(22);
  const ev=new DataView(end.buffer);
  put32(ev,0,0x06054b50); put16(ev,8,opts.diskCount??items.length);
  put16(ev,10,opts.count??items.length); put32(ev,12,cdSize); put32(ev,16,offset);
  const centralOrder=opts.centralOrder ?? centrals.map((_,i)=>i);
  const orderedCentrals=centralOrder.map(i=>centrals[i]);
  const parts=[...locals,...orderedCentrals,end];
  const out=new Uint8Array(parts.reduce((n,b)=>n+b.length,0));
  let at=0; for(const part of parts){out.set(part,at);at+=part.length;}
  if(opts.mutate) opts.mutate(out);
  return out;
}
const docx = () => zip([
  {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
  {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
  {name:"word/document.xml",data:'<document><body/></document>'},
]);

test("validates CRC32 against the standard known-answer vector", async()=>{
  // CRC-32/ISO-HDLC for ASCII "123456789" is 0xcbf43926.
  const archive=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
    {name:"known-vector.bin",data:"123456789",crc:0xcbf43926},
  ]);
  const result=await inspectZipContainer(archive,"docx");
  assert.equal(result.entries,4);
});

test("accepts a minimal structurally valid DOCX package", async()=>{
  const result=await inspectZipContainer(docx(),"docx");
  assert.equal(result.kind,"docx"); assert.equal(result.entries,3);
});

test("handles large flat Office XML metadata without recursive parsing", async()=>{
  const defaults=Array.from({length:3000},(_,i)=>
    `<Default Extension="x${i}" ContentType="application/octet-stream"/>`).join("");
  const archive=zip([
    {name:"[Content_Types].xml",data:`<Types>${defaults}<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>`},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  const result=await inspectZipContainer(archive,"docx");
  assert.equal(result.kind,"docx");
  assert.equal(result.entries,3);
});
test("requires the main content type override to name the actual main part", async()=>{
  const rels='<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>';
  for (const partName of ["/other.xml", "word/document.xml", "/word/../document.xml"]) {
    const archive=zip([
      {name:"[Content_Types].xml",data:`<Types><Override PartName="${partName}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>`},
      {name:"_rels/.rels",data:rels},
      {name:"word/document.xml",data:"<document/>"},
    ]);
    await assert.rejects(()=>inspectZipContainer(archive,"docx"),/unexpected Office package content type or main part name|exactly one main-part content type override/);
  }
});
test("rejects duplicate Office main-part content type overrides", async()=>{
  const archive=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/document.xml" ContentType="application/xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(archive,"docx"),/exactly one main-part content type override/);
});
test("requires one internal root officeDocument relationship to the actual main part", async()=>{
  const base=[
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"word/document.xml",data:"<document/>"},
  ];
  for (const rels of [
    "<Relationships/>",
    '<Relationships><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="other.xml"/></Relationships>',
    '<Relationships><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="r2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
    '<Relationships><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"/></Relationships>',
  ]) {
    await assert.rejects(
      ()=>inspectZipContainer(zip([...base,{name:"_rels/.rels",data:rels}]),"docx"),
      /exactly one officeDocument relationship|does not target its main document/
    );
  }
  const namespaced=zip([
    ...base,
    {name:"_rels/.rels",data:'<r:Relationships xmlns:r="http://schemas.openxmlformats.org/package/2006/relationships"><r:Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></r:Relationships>'},
  ]);
  assert.equal((await inspectZipContainer(namespaced,"docx")).kind,"docx");
});
test("accepts a minimal EPUB with first stored mimetype", async()=>{
  const archive=zip([
    {name:"mimetype",data:"application/epub+zip"},
    {name:"META-INF/container.xml",data:'<container><rootfiles><rootfile full-path="EPUB/package.opf"/></rootfiles></container>'},
    {name:"EPUB/package.opf",data:'<package version="3.0"></package>'},
  ]);
  const result=await inspectZipContainer(archive,"epub");
  assert.equal(result.entries,3);
});
test("rejects traversal and absolute paths", async()=>{
  for(const name of ["../escape","/absolute","C:/drive","a/../b","a\\b"]) {
    await assert.rejects(()=>inspectZipContainer(zip([{name,data:"x"}]),"docx"),/unsafe archive path/);
  }
});

test("rejects Windows device names, alternate streams, and trailing dot or space", async()=>{
  for (const name of ["CON", "folder/NUL.txt", "AUX.xml", "COM¹.txt", "folder/LPT²", "folder/file:stream", "folder/trailing.", "folder/trailing "]) {
    await assert.rejects(
      ()=>inspectZipContainer(zip([{name,data:"x",flags:/[^\x00-\x7f]/.test(name)?0x0800:0}]),"docx"),
      /unsafe archive path/
    );
  }
});
test("rejects Unicode case-folding path collisions", async()=>{
  for (const names of [
    ["Stra\u00dfe.txt", "STRASSE.txt"],
    ["\u03a3igma.txt", "\u03c2igma.txt"],
    ["folder/\ufb03le.txt", "folder/FFIle.txt"],
  ]) {
    await assert.rejects(
      ()=>inspectZipContainer(zip(names.map(name=>({name,data:"x",flags:0x0800}))),"docx"),
      /duplicate normalized or case-colliding path|case-colliding ZIP path component/
    );
  }
});

test("requires the UTF-8 flag for non-ASCII ZIP filenames", async()=>{
  const entries = [
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ];
  await assert.rejects(
    ()=>inspectZipContainer(zip([...entries,{name:"café.txt",data:"x"}]),"docx"),
    /non-ASCII ZIP filename is missing the UTF-8 flag/
  );
  const accepted = await inspectZipContainer(
    zip([...entries,{name:"café.txt",data:"x",flags:0x0800}]),
    "docx"
  );
  assert.equal(accepted.entries,4);
});

test("rejects case-colliding duplicate names", async()=>{
  await assert.rejects(()=>inspectZipContainer(zip([
    {name:"[Content_Types].xml",data:"x"},{name:"[content_types].xml",data:"y"}
  ]),"docx"),/duplicate normalized/);
});

test("rejects file-directory collisions and ambiguous path hierarchies", async()=>{
  const invalid = [
    ["a", "a/b"],
    ["a/b", "a"],
    ["a", "a/"],
    ["A/one", "a/two"],
    ["a//b", "a/c"],
  ];
  for (const names of invalid) {
    const items = names.map((name, index) => ({name, data: name.endsWith("/") ? "" : String(index)}));
    await assert.rejects(
      ()=>inspectZipContainer(zip(items),"docx"),
      /unsafe archive path|empty ZIP path component|file and directory ZIP paths conflict|case-colliding ZIP path component/
    );
  }
});

test("accepts explicit empty directories with consistent child paths", async()=>{
  const archive = zip([
    {name:"folder/",data:""},
    {name:"folder/child.txt",data:"x"},
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  const result = await inspectZipContainer(archive,"docx");
  assert.equal(result.entries,5);
});

test("rejects directory entries carrying non-empty data", async()=>{
  const archive = zip([{name:"folder/",data:"not a directory"}]);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /directory entry must not contain compressed data/
  );
});
test("rejects deflate-only option flags on stored entries", async()=>{
  await assert.rejects(
    ()=>inspectZipContainer(zip([{name:"payload",data:"x",flags:0x0002,method:0}]),"docx"),
    /deflate compression options are invalid for stored entries/
  );
  const validDeflate = await deflateRaw("x");
  const archive = zip([{name:"payload",data:"x",flags:0x0002,method:8,compressed:validDeflate}]);
  // Deflate option bits remain valid for method 8; package checks reject only
  // because this fixture is not a complete DOCX.
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /required entry missing/
  );
});

test("rejects encrypted entries and data descriptors", async()=>{
  await assert.rejects(()=>inspectZipContainer(zip([{name:"a",data:"x",flags:1}]),"docx"),/encrypted/);
  await assert.rejects(()=>inspectZipContainer(zip([{name:"a",data:"x",flags:8}]),"docx"),/data descriptors/);
});
test("rejects symlink and special-file metadata", async()=>{
  await assert.rejects(()=>inspectZipContainer(zip([{name:"a",data:"x",external:(0xa000<<16)}]),"docx"),/symlink or special/);
});

test("rejects DOS/NTFS directory attributes on file paths", async()=>{
  for (const host of [0, 10]) {
    await assert.rejects(
      ()=>inspectZipContainer(zip([{name:"payload",data:"x",madeBy:(host<<8)|20,external:0x10}]),"docx"),
      /filename and DOS directory attribute disagree/
    );
  }
  const accepted = await inspectZipContainer(zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
    {name:"folder/",data:"",madeBy:20,external:0x10},
  ]),"docx");
  assert.equal(accepted.entries,4);
});

test("rejects disagreement between ZIP directory names and Unix file-type metadata", async()=>{
  await assert.rejects(
    ()=>inspectZipContainer(zip([{name:"folder",data:"",external:(0x4000<<16)}]),"docx"),
    /filename and Unix file type disagree/
  );
  await assert.rejects(
    ()=>inspectZipContainer(zip([{name:"folder/",data:"",external:(0x8000<<16)}]),"docx"),
    /filename and Unix file type disagree/
  );
});
test("rejects CRC mismatch", async()=>{
  await assert.rejects(()=>inspectZipContainer(zip([{name:"a",data:"x",crc:0}]),"docx"),/CRC/);
});
test("rejects unsupported compression and ZIP64 markers", async()=>{
  await assert.rejects(()=>inspectZipContainer(zip([{name:"a",data:"x",method:99}]),"docx"),/compression method/);
  const archive=zip([{name:"a",data:"x"}]);
  const view=new DataView(archive.buffer); put16(view,archive.length-12,0xffff); put16(view,archive.length-10,0xffff);
  await assert.rejects(()=>inspectZipContainer(archive,"docx"),/ZIP64|entry count/);
});
test("rejects DTD, external relationships, and macro payloads", async()=>{
  const dtd=zip([
    {name:"[Content_Types].xml",data:'<!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]><Types/>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},{name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(dtd,"docx"),/DTD or external/);
  const external=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship TargetMode="External" Target="https://example.com"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(external,"docx"),/external package/);
  const namespacedExternal=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<r:Relationships xmlns:r="http://schemas.openxmlformats.org/package/2006/relationships"><r:Relationship TargetMode="External" Target="https://example.com"/></r:Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(namespacedExternal,"docx"),/external package/);
  const encodedExternal=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship TargetMode="Exter&#x6e;al" Target="https://example.com"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(encodedExternal,"docx"),/external package/);
  const macro=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},{name:"word/document.xml",data:"<document/>"},
    {name:"word/vbaProject.bin",data:"macro"},
  ]);
  await assert.rejects(()=>inspectZipContainer(macro,"docx"),/macro/);
});
test("rejects malformed archive limits and missing required package entries", async()=>{
  await assert.rejects(()=>inspectZipContainer(docx(),"docx",{maxEntries:2}),/entry count/);
  await assert.rejects(()=>inspectZipContainer(zip([{name:"mimetype",data:"application/epub+zip"}]),"epub"),/required entry missing/);
});


test("rejects EPUB when central-directory order disguises a non-first physical mimetype", async()=>{
  const archive=zip([
    {name:"META-INF/container.xml",data:'<container><rootfiles><rootfile full-path="EPUB/package.opf"/></rootfiles></container>'},
    {name:"mimetype",data:"application/epub+zip"},
    {name:"EPUB/package.opf",data:'<package version="3.0"></package>'},
  ],{centralOrder:[1,0,2]});
  await assert.rejects(
    ()=>inspectZipContainer(archive,"epub"),
    /mimetype must be the first stored entry/
  );
});


test("rejects a compression ratio above the configured bound", async()=>{
  const expanded=new Uint8Array(101).fill(65);
  const archive=zip([{name:"payload",data:new TextDecoder().decode(expanded),compressed:new Uint8Array([0])}]);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /compression ratio exceeds limit/
  );
});

test("rejects local and central header metadata disagreement", async()=>{
  const archive=zip([{name:"payload",data:"safe"}]);
  // Local header CRC is at byte offset 14; central directory follows local data.
  put32(new DataView(archive.buffer),14,0);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /local and central headers disagree/
  );
});

test("rejects a central-directory entry pointing outside the archive", async()=>{
  const archive=zip([{name:"payload",data:"safe"}]);
  const localLength=30+encoder.encode("payload").length+encoder.encode("safe").length;
  const centralOffset=localLength;
  put32(new DataView(archive.buffer),centralOffset+42,0xfffffff0);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /truncated 32-bit field|invalid local file header/
  );
});


test("rejects invalid or unbounded custom parser limits", async()=>{
  const archive=docx();
  for(const limits of [
    {maxEntryBytes:0},
    {maxTotalBytes:-1},
    {maxEntries:1.5},
    {maxArchiveBytes:Infinity},
    {maxCompressionRatio:0},
    {maxCompressionRatio:NaN},
    {maxNameBytes:65536},
    {maxArchiveBytes:50 * 1024 * 1024 + 1},
    {maxEntries:257},
    {maxNameBytes:241},
    {maxEntryBytes:20 * 1024 * 1024 + 1},
    {maxTotalBytes:80 * 1024 * 1024 + 1},
    {maxCompressionRatio:101},
    {unknownLimit:10},
    null,
    [],
  ]) {
    await assert.rejects(
      ()=>inspectZipContainer(archive,"docx",limits),
      /invalid custom limits|unknown custom limit|invalid limit|invalid or excessive compression ratio|limit exceeds hard ceiling/
    );
  }
});



async function deflateRaw(value) {
  const stream = new Blob([encoder.encode(value)]).stream()
    .pipeThrough(new CompressionStream("deflate-raw"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

test("accepts valid deflate entries without chunk-copy reconstruction", async()=>{
  const items=[
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document><body/></document>"},
  ];
  for (const item of items) {
    item.method=8;
    item.compressed=await deflateRaw(item.data);
  }
  const result=await inspectZipContainer(zip(items),"docx");
  assert.equal(result.entries,3);
});

test("cancels deflate output immediately when it exceeds the declared size", async()=>{
  const noisy=Array.from({length:4096},(_,i)=>String.fromCharCode(33+(i*73%90))).join("");
  const compressed=await deflateRaw(noisy);
  const archive=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
    {name:"payload.bin",data:noisy,method:8,compressed,declaredSize:1},
  ]);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /decompressed entry exceeds declared or configured size/
  );
});

test("rejects unsupported archive input types and package kinds", async()=>{
  await assert.rejects(()=>inspectZipContainer("not bytes","docx"),/invalid archive input/);
  await assert.rejects(()=>inspectZipContainer(docx(),"zip"),/unsupported container family/);
});


test("rejects unreferenced prefix bytes before the first local ZIP record", async()=>{
  const original=docx();
  const prefix=encoder.encode("untrusted-prefix");
  const archive=new Uint8Array(prefix.length+original.length);
  archive.set(prefix,0);
  archive.set(original,prefix.length);
  const view=new DataView(archive.buffer);
  const eocd=archive.length-22;
  const oldCentralOffset=view.getUint32(eocd+16,true);
  const count=view.getUint16(eocd+10,true);
  view.setUint32(eocd+16,oldCentralOffset+prefix.length,true);
  let pos=oldCentralOffset+prefix.length;
  for(let i=0;i<count;i++){
    const nameLen=view.getUint16(pos+28,true);
    const extraLen=view.getUint16(pos+30,true);
    const commentLen=view.getUint16(pos+32,true);
    view.setUint32(pos+42,view.getUint32(pos+42,true)+prefix.length,true);
    pos+=46+nameLen+extraLen+commentLen;
  }
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /unreferenced data before local entries/
  );
});


test("rejects malformed or non-well-formed package XML", async()=>{
  const malformed = [
    "<document>",
    "<document></body>",
    "<document/><extra/>",
    "<document attr='unterminated></document>",
    "<document attr='one' attr='two'/>",
    "<document>&undeclared;</document>",
    "<document>&#xFFFE;</document>",
    "<document>&#65535;</document>",
    "<document>" + String.fromCharCode(0xfffe) + "</document>",
    "<document>text</document>trailing",
    "<document/>\u00a0",
    "<document><!-- invalid -- comment --></document>",
    "<document><!-- invalid trailing hyphen ---></document>",
    "<document><![CDATA[unterminated</document>",
    "<?xml?><document/>",
    "<?xml version=\"1.1\"?><document/>",
    "<document>&#X41;</document>",
    "<?XML version=\"1.0\"?><document/>",
    "<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><document/>",
  ];
  for (const xml of malformed) {
    const archive=zip([
      {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
      {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
      {name:"word/document.xml",data:xml},
    ]);
    await assert.rejects(
      ()=>inspectZipContainer(archive,"docx"),
      /malformed|mismatched|multiple XML root|unquoted|unterminated XML attribute|invalid less-than in XML attribute|duplicate XML attribute|undeclared XML entity|invalid XML character|text outside|CDATA|incomplete XML|invalid XML declaration/
    );
  }
});

test("accepts XML at the exact maximum nesting depth", async()=>{
  const atLimit = "<document>" + "<node>".repeat(255) + "</node>".repeat(255) + "</document>";
  const archive=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:atLimit},
  ]);
  const result=await inspectZipContainer(archive,"docx");
  assert.equal(result.entries,3);
});

test("rejects XML nesting deeper than the fixed parser limit", async()=>{
  const tooDeep = "<document>" + "<node>".repeat(256) + "</node>".repeat(256) + "</document>";
  const archive=zip([
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:tooDeep},
  ]);
  await assert.rejects(
    ()=>inspectZipContainer(archive,"docx"),
    /XML nesting depth exceeds limit/
  );
});

test("accepts valid XML 1.0 declarations and processing instructions", async()=>{
  const archive=zip([
    {name:"[Content_Types].xml",data:'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<?xml version="1.0" standalone="no"?><Relationships><?package metadata?><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships><?after-root allowed?>'},
    {name:"word/document.xml",data:'<?xml version="1.0" encoding="UTF-8"?><document/> <?post-root allowed?>'},
  ]);
  const result=await inspectZipContainer(archive,"docx");
  assert.equal(result.entries,3);
});

test("rejects package markers that appear only in XML comments or CDATA", async()=>{
  const fakeTypes=zip([
    {name:"[Content_Types].xml",data:'<Types><!-- <Override PartName="/word/document.xml" ContentType="wordprocessingml.document.main+xml"/> --></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:"<document/>"},
  ]);
  await assert.rejects(()=>inspectZipContainer(fakeTypes,"docx"),/unexpected Office package content type|exactly one main-part content type override/);

  const fakeEpub=zip([
    {name:"mimetype",data:"application/epub+zip"},
    {name:"META-INF/container.xml",data:'<container><![CDATA[<rootfile full-path="EPUB/package.opf"/>]]></container>'},
    {name:"EPUB/package.opf",data:'<package/>'},
  ]);
  await assert.rejects(()=>inspectZipContainer(fakeEpub,"epub"),/EPUB package document is missing/);

  const fakePackage=zip([
    {name:"mimetype",data:"application/epub+zip"},
    {name:"META-INF/container.xml",data:'<container><rootfile full-path="EPUB/package.opf"/></container>'},
    {name:"EPUB/package.opf",data:'<notPackage><!-- <package/> --></notPackage>'},
  ]);
  await assert.rejects(()=>inspectZipContainer(fakePackage,"epub"),/invalid EPUB package document/);
});

test("accepts package XML with comments, processing instructions, CDATA and predefined entities", async()=>{
  const archive=zip([
    {name:"[Content_Types].xml",data:'<?xml version="1.0"?><Types><!-- package types --><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="r1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
    {name:"word/document.xml",data:'<document><![CDATA[plain text]]></document>'},
  ]);
  const result=await inspectZipContainer(archive,"docx");
  assert.equal(result.entries,3);
});


test("rejects malformed QName local-name starts", async()=>{
  for (const badName of ["ns:1root", "ns:-root", "ns:.root"]) {
    const archive=zip([
      {name:"[Content_Types].xml",data:"<" + badName + "/>"},
      {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
      {name:"word/document.xml",data:"<document/>"},
    ]);
    await assert.rejects(()=>inspectZipContainer(archive,"docx"),/malformed XML name/);
  }
});


test("rejects directory entries with compressed payload metadata", async()=>{
  const cases=[
    {name:"folder/",data:"",method:8,compressed:Uint8Array.of(3,0)},
    {name:"folder/",data:"",crc:1},
  ];
  for(const item of cases){
    await assert.rejects(()=>inspectZipContainer(zip([item]),"docx"),/directory entry must not contain compressed data/);
  }
});


test("Edge-sized limits accept only tighter bounds and reject any raised ceiling", async () => {
  const archive = docx();
  const result = await inspectZipContainer(archive, "docx", {
    maxArchiveBytes: 20 * 1024 * 1024,
    maxEntries: 128,
    maxNameBytes: 240,
    maxEntryBytes: 8 * 1024 * 1024,
    maxTotalBytes: 20 * 1024 * 1024,
    maxCompressionRatio: 50,
  });
  assert.equal(result.kind, "docx");
  await assert.rejects(() => inspectZipContainer(archive, "docx", {
    maxArchiveBytes: 60 * 1024 * 1024,
  }), /limit exceeds hard ceiling/);
  await assert.rejects(() => inspectZipContainer(archive, "docx", {
    maxTotalBytes: 81 * 1024 * 1024,
  }), /limit exceeds hard ceiling/);
});


test("resolves EPUB package URI paths before traversal validation", async () => {
  const valid = zip([
    {name:"mimetype",data:"application/epub+zip"},
    {name:"META-INF/container.xml",data:'<container><rootfiles><rootfile full-path="EPUB/my%20book.opf"/></rootfiles></container>'},
    {name:"EPUB/my book.opf",data:'<package version="3.0"></package>'},
  ]);
  assert.equal((await inspectZipContainer(valid,"epub")).kind,"epub");

  for (const fullPath of [
    "EPUB/%2e%2e/evil.opf",
    "EPUB/%2E%2E/evil.opf",
    "EPUB/%5c%5cserver/evil.opf",
    "EPUB%2f..%2fevil.opf",
    "EPUB/%2e/evil.opf",
    "EPUB/%3a/evil.opf",
    "EPUB/%00evil.opf",
    "EPUB/bad%zz.opf",
    "EPUB/book.opf?download=1",
    "EPUB/book.opf#fragment",
  ]) {
    const archive = zip([
      {name:"mimetype",data:"application/epub+zip"},
      {name:"META-INF/container.xml",data:`<container><rootfiles><rootfile full-path="${fullPath}"/></rootfiles></container>`},
      {name:"EPUB/book.opf",data:'<package version="3.0"></package>'},
    ]);
    await assert.rejects(
      ()=>inspectZipContainer(archive,"epub"),
      /unsafe archive path|invalid EPUB package document URI|query or fragment|invalid URI|invalid percent/i
    );
  }
});


test("validates XML namespace bindings and expanded attribute names", async () => {
  const base = [
    {name:"[Content_Types].xml",data:'<Types><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'},
    {name:"_rels/.rels",data:'<Relationships><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'},
  ];
  const valid = zip([
    ...base,
    {name:"word/document.xml",data:'<d:document xmlns:d="urn:doc" xmlns:a="urn:attrs" xmlns:b="urn:other"><d:body a:id="one" b:id="two"><node xmlns="urn:default"><child xmlns=""><leaf/></child></node></d:body></d:document>'},
  ]);
  assert.equal((await inspectZipContainer(valid,"docx")).kind,"docx");

  const invalidXml = [
    '<unbound:document/>',
    '<document unbound:flag="x"/>',
    '<document xmlns:xml="urn:not-xml"/>',
    '<document xmlns:xmlns="urn:bad"/>',
    '<document xmlns:p="http://www.w3.org/2000/xmlns/"/>',
    '<document xmlns:p=""/>',
    '<p:document xmlns:p="urn:p" xmlns:q="urn:p" p:id="one" q:id="two"/>',
    '<xmlns:document/>',
  ];
  for (const xml of invalidXml) {
    const archive = zip([
      ...base,
      {name:"word/document.xml",data:xml},
    ]);
    await assert.rejects(
      () => inspectZipContainer(archive,"docx"),
      /namespace|duplicate expanded XML attribute|xmlns prefix is forbidden/
    );
  }
});
