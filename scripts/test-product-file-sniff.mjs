import test from 'node:test';
import assert from 'node:assert/strict';
import { ALLOWED, MAX_BYTES, readBodyBounded, sniff } from '../supabase/functions/validate-product-file/validation.mjs';

const bytes = (...values) => new Uint8Array(values);
test('supported binary signatures are identified', () => {
  const samples = [
    [bytes(0x25,0x50,0x44,0x46,0x2d), 'application/pdf', 'application/pdf'],
    [bytes(0xff,0xd8,0xff,0xe0), 'image/jpeg', 'image/jpeg'],
    [bytes(0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a), 'image/png', 'image/png'],
    [bytes(0x52,0x49,0x46,0x46,0,0,0,0,0x57,0x45,0x42,0x50), 'image/webp', 'image/webp'],
    [bytes(0x49,0x44,0x33,0x04), 'audio/mpeg', 'audio/mpeg'],
    [bytes(0xff,0xfb,0x90,0x64), 'audio/mpeg', 'audio/mpeg'],
    [bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x6d,0x70,0x34,0x32,0,0,0,0), 'video/mp4', 'video/mp4'],
    [bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x4d,0x34,0x41,0x20,0,0,0,0), 'audio/mp4', 'audio/mp4'],
    [bytes(0,0,0,20,0x66,0x74,0x79,0x70,0x69,0x73,0x6f,0x6d,0,0,0,0,0x6d,0x70,0x34,0x32), 'video/mp4', 'video/mp4'],
  ];
  for (const [input, declared, expected] of samples) {
    assert.equal(sniff(input, declared), expected);
    assert.ok(ALLOWED.has(expected));
  }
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
  const videoBrand = bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x6d,0x70,0x34,0x32);
  const audioBrand = bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x4d,0x34,0x41,0x20);
  assert.equal(sniff(videoBrand, 'audio/mp4'), null, 'video brand must not pass as audio');
  assert.equal(sniff(audioBrand, 'video/mp4'), null, 'audio brand must not pass as video');
  const fakeVideoMinorVersion = bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x69,0x73,0x6f,0x6d,0x6d,0x70,0x34,0x32);
  const fakeAudioMinorVersion = bytes(0,0,0,16,0x66,0x74,0x79,0x70,0x69,0x73,0x6f,0x6d,0x4d,0x34,0x41,0x20);
  assert.equal(sniff(fakeVideoMinorVersion, 'video/mp4'), null, 'minor_version bytes must not spoof a video brand');
  assert.equal(sniff(fakeAudioMinorVersion, 'audio/mp4'), null, 'minor_version bytes must not spoof an audio brand');
  assert.equal(sniff(bytes(0,0,0,0,0x66,0x74,0x79,0x70,0x6d,0x70,0x34,0x32), 'video/mp4'), null,
    'invalid ftyp box length must fail closed');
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


test('text validator rejects hidden markup and dangerous control characters', () => {
  const cases = [
    ['\uFEFF<html><body>active</body></html>', 'text/plain'],
    ['ordinary prefix <script>alert(1)</script>', 'text/plain'],
    ['<!-- comment --><svg onload=alert(1)>', 'text/plain'],
    ['safe text\u0001hidden control', 'text/plain'],
    ['safe text\u007fDEL', 'text/plain'],
    ['safe text\u0085NEL', 'text/csv'],
  ];
  for (const [value, mime] of cases) {
    assert.equal(sniff(new TextEncoder().encode(value), mime), null, JSON.stringify(value));
  }
  assert.equal(sniff(new TextEncoder().encode('tab\there\nnext line\r\n'), 'text/plain'), 'text/plain');
});

test('CSV validator rejects malformed quoting and inconsistent rows', () => {
  const invalid = [
    'name,price\n"book,100\n',
    'name,price\nbook,100"\n',
    'name,price\nbook\n',
    'name,price\n"book"x,100\n',
    'name,price\nbook,100\rbroken',
    'name,price\nbook,100\nextra,columns,here\n',
  ];
  for (const value of invalid) {
    assert.equal(sniff(new TextEncoder().encode(value), 'text/csv'), null, value);
  }
});

test('CSV validator accepts quoted commas, escaped quotes, BOM and final newline', () => {
  const valid = [
    'name,price\nBook,100\n',
    '\uFEFFname,description\r\nBook,"A, practical guide"\r\n',
    'name,description\nBook,"He said ""hello"""\n',
    'single-column\nsecond row\n',
  ];
  for (const value of valid) {
    assert.equal(sniff(new TextEncoder().encode(value), 'text/csv'), 'text/csv', value);
  }
});


test('text and CSV edge cases preserve valid UTF-8 while rejecting malformed encodings and line endings', () => {
  assert.equal(sniff(new TextEncoder().encode('\uFEFFplain text\n'), 'text/plain'), 'text/plain');
  assert.equal(sniff(bytes(0xc3, 0x28), 'text/csv'), null, 'malformed UTF-8 must fail closed');
  assert.equal(sniff(new TextEncoder().encode('name,price\rbook,100'), 'text/csv'), null,
    'bare carriage returns must fail closed');
  assert.equal(sniff(new TextEncoder().encode('"",value\n,empty\n'), 'text/csv'), 'text/csv',
    'quoted and unquoted empty fields are valid CSV cells');
});


test('CSV validator rejects spreadsheet formula prefixes in quoted and unquoted cells', () => {
  const dangerous = [
    'name,price\\n=HYPERLINK("https://example.invalid","click") ,10\\n',
    'name,description\\nBook,"=1+1"\\n',
    'name,description\\nBook,"  +SUM(A1:A2)"\\n',
    'name,description\\nBook,\\t@SUM(A1)\\n',
    'name,description\\nBook,-1+2\\n',
    'name,description\\nBook,"\\r=1+1"\\n',
  ];
  for (const value of dangerous) {
    assert.equal(sniff(new TextEncoder().encode(value), 'text/csv'), null, value);
  }
});
test('CSV validator continues to accept ordinary negative values and text cells', () => {
  const safe = [
    'item,price\\nBook,-12\\n',
    'item,description\\nBook,"A useful guide"\\n',
    'item,description\\nBook,"  starts with ordinary text"\\n',
  ];
  for (const value of safe) {
    assert.equal(sniff(new TextEncoder().encode(value), 'text/csv'), 'text/csv', value);
  }
});
