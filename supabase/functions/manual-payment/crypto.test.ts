import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { decryptAccountNumber, encryptAccountNumber } from "./crypto.ts";

const key= btoa(String.fromCharCode(...new Uint8Array(32).fill(7)));
const wrongKey=btoa(String.fromCharCode(...new Uint8Array(32).fill(9)));

Deno.test("AES-GCM encrypts and decrypts receiving account numbers",async()=>{
  const encrypted=await encryptAccountNumber("01712345678",key);
  assertEquals(encrypted.startsWith("v1:"),true);
  assertEquals(encrypted.includes("01712345678"),false);
  assertEquals(await decryptAccountNumber(encrypted,key),"01712345678");
});

Deno.test("AES-GCM uses a fresh IV for each encryption",async()=>{
  const first=await encryptAccountNumber("01812345678",key);
  const second=await encryptAccountNumber("01812345678",key);
  assertEquals(first===second,false);
});

Deno.test("AES-GCM rejects a wrong key and tampered ciphertext",async()=>{
  const encrypted=await encryptAccountNumber("01912345678",key);
  await assertRejects(()=>decryptAccountNumber(encrypted,wrongKey));
  const encoded=encrypted.slice(3);
  const last=encoded.at(-1)==="A"?"B":"A";
  await assertRejects(()=>decryptAccountNumber("v1:"+encoded.slice(0,-1)+last,key));
});

Deno.test("AES-GCM rejects missing, malformed and unsupported key material",async()=>{
  await assertRejects(()=>encryptAccountNumber("01712345678",undefined));
  await assertRejects(()=>encryptAccountNumber("01712345678",btoa("short")));
  await assertRejects(()=>decryptAccountNumber("v2:invalid",key));
});
