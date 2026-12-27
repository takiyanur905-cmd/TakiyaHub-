const KEY_ID_PATTERN=/^[A-Za-z0-9_-]{1,64}$/;
const BASE64_PATTERN=/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;

function decodeBase64(value:string):Uint8Array {
  if(!value || !BASE64_PATTERN.test(value)) throw new Error("Invalid base64");
  const binary=atob(value);
  const bytes=Uint8Array.from(binary,c=>c.charCodeAt(0));
  if(encodeBase64(bytes)!==value) throw new Error("Non-canonical base64");
  return bytes;
}
function encodeBase64(value:Uint8Array):string {
  let binary="";
  for(const byte of value) binary+=String.fromCharCode(byte);
  return btoa(binary);
}
function asArrayBuffer(value:Uint8Array):ArrayBuffer {
  const copy=new Uint8Array(value.byteLength);
  copy.set(value);
  return copy.buffer;
}
interface ParsedKeyring {
  activeKeyId:string;
  keys:Map<string,CryptoKey>;
}
async function parseKeyring(encoded:string|undefined):Promise<ParsedKeyring> {
  if(!encoded || encoded.length>16384) throw new Error("Manual payment keyring is unavailable or invalid");
  let parsed:unknown;
  try { parsed=JSON.parse(encoded); } catch { throw new Error("Manual payment keyring is invalid"); }
  if(!parsed || typeof parsed!=="object" || Array.isArray(parsed)) throw new Error("Manual payment keyring is invalid");
  const root=parsed as Record<string,unknown>;
  if(typeof root.activeKeyId!=="string" || !KEY_ID_PATTERN.test(root.activeKeyId) ||
     !root.keys || typeof root.keys!=="object" || Array.isArray(root.keys))
    throw new Error("Manual payment keyring structure is invalid");
  const entries=Object.entries(root.keys as Record<string,unknown>);
  if(entries.length<1 || entries.length>16) throw new Error("Manual payment keyring key count is invalid");
  const keys=new Map<string,CryptoKey>();
  for(const [id,encodedKey] of entries) {
    if(!KEY_ID_PATTERN.test(id) || typeof encodedKey!=="string") throw new Error("Manual payment key entry is invalid");
    const raw=decodeBase64(encodedKey);
    if(raw.length!==32) throw new Error("Manual payment keys must be 32 bytes");
    const key=await crypto.subtle.importKey("raw",asArrayBuffer(raw),{name:"AES-GCM"},false,["encrypt","decrypt"]);
    keys.set(id,key);
  }
  if(!keys.has(root.activeKeyId)) throw new Error("Active payment encryption key is missing");
  return {activeKeyId:root.activeKeyId,keys};
}
function aadFor(keyId:string):ArrayBuffer {
  return asArrayBuffer(new TextEncoder().encode("takiya-manual-payment:v2:"+keyId));
}

export async function encryptAccountNumber(number:string,keyringJson:string|undefined):Promise<string> {
  if(typeof number!=="string" || number.length<1 || number.length>128) throw new Error("Invalid receiving account value");
  const keyring=await parseKeyring(keyringJson);
  const key=keyring.keys.get(keyring.activeKeyId);
  if(!key) throw new Error("Active payment encryption key is unavailable");
  const iv=new Uint8Array(12);
  crypto.getRandomValues(iv);
  const plaintext=new TextEncoder().encode(number);
  const encrypted=await crypto.subtle.encrypt(
    {name:"AES-GCM",iv:asArrayBuffer(iv),additionalData:aadFor(keyring.activeKeyId),tagLength:128},
    key,asArrayBuffer(plaintext)
  );
  const combined=new Uint8Array(iv.length+encrypted.byteLength);
  combined.set(iv);
  combined.set(new Uint8Array(encrypted),iv.length);
  return "v2:"+keyring.activeKeyId+":"+encodeBase64(combined);
}

export async function decryptAccountNumber(ciphertext:string,keyringJson:string|undefined):Promise<string> {
  if(typeof ciphertext!=="string" || ciphertext.length>4096) throw new Error("Encrypted account data is invalid");
  const parts=ciphertext.split(":");
  if(parts.length!==3 || parts[0]!=="v2" || !KEY_ID_PATTERN.test(parts[1])) throw new Error("Unsupported encrypted account format");
  const keyring=await parseKeyring(keyringJson);
  const key=keyring.keys.get(parts[1]);
  if(!key) throw new Error("Encryption key ID is unavailable");
  const combined=decodeBase64(parts[2]);
  if(combined.length<29) throw new Error("Encrypted account data is invalid");
  const iv=combined.subarray(0,12);
  const encrypted=combined.subarray(12);
  const plaintext=await crypto.subtle.decrypt(
    {name:"AES-GCM",iv:asArrayBuffer(iv),additionalData:aadFor(parts[1]),tagLength:128},
    key,asArrayBuffer(encrypted)
  );
  return new TextDecoder("utf-8",{fatal:true}).decode(plaintext);
}
