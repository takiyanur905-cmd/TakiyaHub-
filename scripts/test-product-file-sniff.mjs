import test from 'node:test';
import assert from 'node:assert/strict';
import { ALLOWED, MAX_BYTES, readBodyBounded, sniff } from '../supabase/functions/validate-product-file/validation.mjs';

const bytes = (...values) => new Uint8Array(values);
const ftyp = (...brands) => {
  const out = new Uint8Array(16 + Math.max(0, brands.length - 1) * 4);
  const size = out.length;
  out.set([size >>> 24, size >>> 16 & 255, size >>> 8 & 255, size & 255, 0x66, 0x74, 0x79, 0x70]);
  if (brands.length) {
    for (let i = 0; i < 4; i++) out[8 + i] = brands[0].charCodeAt(i);
    brands.slice(1).forEach((brand, index) => {
      for (let i = 0; i < 4; i++) out[16 + index * 4 + i] = brand.charCodeAt(i);
    });
  }
  return out;
};

test('supported binary signatures are identified', () => {
  const samples = [
    [bytes(0x25,0x50,0x44,0x46,0x2d), 'application/pdf', 'application/pdf'],
    [bytes(0xff,0xd8,0xff,0xe0), 'image/jpeg', 'image/jpeg'],
    [bytes(0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a), 'image/png', 'image/png'],
    [bytes(0x52,0x49,0x46,0x46,0,0,0,0,0x57,0x45,0x42,0x50), 'image/webp', 'image/webp'],
    [bytes(0x49,0x44,0x33,0x04), 'audio/mpeg', 'audio/mpeg'],
    [bytes(0xff,0xfb,0x90,0x64), 'audio/mpeg', 'audio/mpeg'],
    [ftyp('isom', 'mp42'), 'video/mp4', 'video/mp4'],
    [ftyp('M4A ', 'isom'), 'audio/mp4', 'audio/mp4'],
  ];
  for (const [input, declared, expected] of samples) {
    assert.equal(sniff(input, declared), expected);
    assert.ok(ALLOWED.has(expected));
  }
});

test('MP4 media type is derived from correctly parsed ftyp brands, not seller MIME', () => {
  const audio = ftyp('M4A ', 'isom');
  const video = ftyp('isom', 'avc1');
  assert.equal(sniff(audio, 'video/mp4'), 'audio/mp4');
  assert.equal(sniff(video, 'audio/mp4'), 'video/mp4');
  assert.equal(sniff(ftyp('M4A ', 'avc1'), 'audio/mp4'), null);
  assert.equal(sniff(ftyp('isom'), 'audio/mp4'), 'video/mp4');
  assert.equal(sniff(ftyp('zzzz'), 'video/mp4'), null);
});

test('malformed and truncated MP4 ftyp boxes fail closed', () => {
  const truncated = ftyp('isom').slice(0, 15);
  const oversized = ftyp('isom');
  oversized[3] = 255;
  const misaligned = ftyp('isom', 'mp42');
  misaligned[3] -= 1;
  assert.equal(sniff(truncated, 'video/mp4'), null);
  assert.equal(sniff(oversized, 'video/mp4'), null);
  assert.equal(sniff(misaligned, 'video/mp4'), null);
  assert.equal(sniff(bytes(0,0,0,0,0x66,0x74,0x79,0x70), 'video/mp4'), null);
});

test('text formats require valid UTF-8 and reject obvious active HTML', () => {
  assert.equal(sniff(new TextEncoder().encode('hello marketplace\n'), 'text/plain'), 'text/plain');
  assert.equal(sniff(new TextEncoder().encode('title,price\nBook,100\n'), 'text/csv'), 'text/csv');
  for (const value of ['<html><script>alert(1)</script></html>', '  <!doctype html><html>', '<iframe src=x></iframe>']) {
    assert.equal(sniff(new TextEncoder().encode(value), 'text/plain'), null);
  }
  assert.equal(sniff(bytes(0x80,0x80,0x00), 'text/plain'), null);
  assert.equal(sniff(bytes(0x61,0x00,0x62), 'text/csv'), null);
});

test('declared MIME must agree with detected bytes; archive containers fail closed', () => {
  const pdf = bytes(0x25,0x50,0x44,0x46,0x2d);
  assert.equal(sniff(pdf, 'image/png'), 'application/pdf');
  assert.notEqual(sniff(pdf, 'image/png'), 'image/png');
  assert.equal(sniff(bytes(0x50,0x4b,0x03,0x04), 'application/zip'), null);
  assert.equal(sniff(bytes(0x50,0x4b,0x03,0x04), 'application/pdf'), null);
  assert.equal(sniff(bytes(), 'text/plain'), null);
});

test('size ceiling is 50 MiB and invalid input types fail closed', () => {
  assert.equal(MAX_BYTES, 50 * 1024 * 1024);
  assert.equal(sniff('not bytes', 'text/plain'), null);
  assert.equal(sniff(bytes(0x25,0x50,0x44,0x46,0x2d), null), null);
});

test('bounded request reader accepts valid UTF-8 within limit', async () => {
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(new TextEncoder().encode('{"product_id":'));
      controller.enqueue(new TextEncoder().encode('"abc"}'));
      controller.close();
    },
  });
  assert.equal(await readBodyBounded(stream, 64), '{"product_id":"abc"}');
});

test('bounded request reader cancels oversized streams before buffering further chunks', async () => {
  let cancelled = false;
  let pulls = 0;
  const stream = new ReadableStream({
    pull(controller) {
      pulls += 1;
      controller.enqueue(new Uint8Array(8));
      if (pulls > 2) controller.close();
    },
    cancel() { cancelled = true; },
  }, { highWaterMark: 0 });
  await assert.rejects(readBodyBounded(stream, 10), /Request body too large/);
  assert.equal(cancelled, true);
  assert.equal(pulls, 2, 'reader must cancel on the second chunk before another pull');
});

test('bounded request reader rejects invalid UTF-8 and invalid limits', async () => {
  const invalid = new ReadableStream({
    start(controller) { controller.enqueue(bytes(0xff)); controller.close(); },
  });
  await assert.rejects(readBodyBounded(invalid, 8), /encoded data|UTF-8/i);
  await assert.rejects(readBodyBounded(new ReadableStream(), -1), /byte limit/);
});
