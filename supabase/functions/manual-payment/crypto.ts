function decodeBase64(value: string): Uint8Array {
  const binary=atob(value);
  return Uint8Array.from(binary,c=>c.charCodeAt(0));
}
function encodeBase64(value: Uint8Array): string {
  let binary="";
  for(const byte of value) binary+=String.fromCharCode(byte);
  return btoa(binary);
}
async function encryptionKey(encoded: string | undefined): Promise<CryptoKey> {
  if(!encoded) throw new Error("Manual payment encryption key is not configured");
  const raw=decodeBase64(encoded);
  if(raw.length!==32) throw new Error("Manual payment encryption key must be 32 bytes");
  const keyBuffer=new ArrayBuffer(32);
  new Uint8Array(keyBuffer).set(raw);
  return crypto.subtle.importKey("raw",keyBuffer,{name:"AES-GCM"},false,["encrypt","decrypt"]);
}
export async function encryptAccountNumber(number: string, encodedKey: string | undefined): Promise<string> {
  const ivBuffer=new ArrayBuffer(12),iv=new Uint8Array(ivBuffer);
  crypto.getRandomValues(iv);
  const encrypted=await crypto.subtle.encrypt({name:"AES-GCM",iv:ivBuffer},await encryptionKey(encodedKey),new TextEncoder().encode(number));
  const combined=new Uint8Array(iv.length+encrypted.byteLength);
  combined.set(iv);combined.set(new Uint8Array(encrypted),iv.length);
  return "v1:"+encodeBase64(combined);
}
export async function decryptAccountNumber(ciphertext: string, encodedKey: string | undefined): Promise<string> {
  if(!ciphertext.startsWith("v1:")) throw new Error("Unsupported encrypted account format");
  const combined=decodeBase64(ciphertext.slice(3));
  if(combined.length<29) throw new Error("Encrypted account data is invalid");
  const ivBuffer=new ArrayBuffer(12),dataBuffer=new ArrayBuffer(combined.length-12);
  new Uint8Array(ivBuffer).set(combined.subarray(0,12));
  new Uint8Array(dataBuffer).set(combined.subarray(12));
  const plain=await crypto.subtle.decrypt({name:"AES-GCM",iv:ivBuffer},await encryptionKey(encodedKey),dataBuffer);
  return new TextDecoder("utf-8",{fatal:true}).decode(plain);
}
