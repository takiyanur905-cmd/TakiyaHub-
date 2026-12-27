import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { decryptAccountNumber, encryptAccountNumber } from "./crypto.ts";

function key(value:number):string {
  return btoa(String.fromCharCode(...new Uint8Array(32).fill(value)));
}
function keyring(activeKeyId:string,keys:Record<string,string>):string {
  return JSON.stringify({activeKeyId,keys});
}
const oldKeyring=keyring("2026-12",{"2026-12":key(7)});
const wrongKeyring=keyring("2026-12",{"2026-12":key(9)});

Deno.test("AES-GCM v2 encrypts and decrypts receiving account numbers",async()=>{
  const encrypted=await encryptAccountNumber("01712345678",oldKeyring);
  assertEquals(encrypted.startsWith("v2:2026-12:"),true);
  assertEquals(encrypted.includes("01712345678"),false);
  assertEquals(await decryptAccountNumber(encrypted,oldKeyring),"01712345678");
});

Deno.test("AES-GCM v2 uses a fresh IV for each encryption",async()=>{
  const first=await encryptAccountNumber("01812345678",oldKeyring);
  const second=await encryptAccountNumber("01812345678",oldKeyring);
  assertEquals(first===second,false);
});

Deno.test("AES-GCM v2 rejects wrong keys, tampering, unknown key IDs and header substitution",async()=>{
  const encrypted=await encryptAccountNumber("01912345678",oldKeyring);
  await assertRejects(()=>decryptAccountNumber(encrypted,wrongKeyring));
  const parts=encrypted.split(":");
  const encoded=parts[2];
  const last=encoded.at(-2)==="A"?"B":"A";
  await assertRejects(()=>decryptAccountNumber("v2:"+parts[1]+":"+encoded.slice(0,-2)+last+encoded.slice(-1),oldKeyring));
  await assertRejects(()=>decryptAccountNumber("v2:unknown:"+encoded,oldKeyring));
  const withOtherKey=keyring("2026-12",{"2026-12":key(7),"other-key":key(8)});
  await assertRejects(()=>decryptAccountNumber("v2:other-key:"+encoded,withOtherKey));
});

Deno.test("key rotation retains old decrypt key while new writes use active key",async()=>{
  const oldCiphertext=await encryptAccountNumber("01612345678",oldKeyring);
  const rotated=keyring("2027-01",{"2026-12":key(7),"2027-01":key(8)});
  assertEquals(await decryptAccountNumber(oldCiphertext,rotated),"01612345678");
  const newCiphertext=await encryptAccountNumber("01612345678",rotated);
  assertEquals(newCiphertext.startsWith("v2:2027-01:"),true);
  assertEquals(await decryptAccountNumber(newCiphertext,rotated),"01612345678");
  const retired=keyring("2027-01",{"2027-01":key(8)});
  await assertRejects(()=>decryptAccountNumber(oldCiphertext,retired));
});

Deno.test("keyring parser rejects missing, malformed, weak and incomplete key material",async()=>{
  await assertRejects(()=>encryptAccountNumber("01712345678",undefined));
  await assertRejects(()=>encryptAccountNumber("01712345678","not-json"));
  await assertRejects(()=>encryptAccountNumber("01712345678",keyring("missing",{"other":key(7)})));
  await assertRejects(()=>encryptAccountNumber("01712345678",keyring("weak",{"weak":btoa("short")})));
  await assertRejects(()=>encryptAccountNumber("01712345678",keyring("bad",{"bad":"%%%"})));
  await assertRejects(()=>encryptAccountNumber("01712345678",keyring("too-many",Object.fromEntries(Array.from({length:17},(_,i)=>["k"+i,key(i)])))));
  await assertRejects(()=>decryptAccountNumber("v1:legacy-format",oldKeyring));
  await assertRejects(()=>decryptAccountNumber("v2:2026-12:invalid-base64!",oldKeyring));
  await assertRejects(()=>decryptAccountNumber("v2:2026-12:"+"A".repeat(5000),oldKeyring));
  await assertRejects(()=>encryptAccountNumber("",oldKeyring));
});
