import test from 'node:test';
import assert from 'node:assert/strict';
import { ALLOWED, MAX_BYTES, sniff } from '../supabase/functions/validate-product-file/validation.mjs';

const bytes = (...values) => new Uint8Array(values);
test('supported binary signatures are identified', () => {
  const samples = [
    [bytes(0x25,0x50,0x44,0x46,0x2d), 'application/pdf', 'application/pdf'],
    [bytes(0xff,0xd8,0xff,0xe0), 'image/jpeg', 'image/jpeg'],
    [bytes(0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a), 'image/png', 'image/png'],
    [bytes(0x52,0x49,0x46,0x46,0,0,0,0,0x57,0x45,0x42,0x50), 'image/webp', 'image/webp'],
    [bytes(0x49,0x44,0x33,0x04), 'audio/mpeg', 'audio/mpeg'],
    [bytes(0xff,0xfb,0x90,0x64), 'audio/mpeg', 'audio/mpeg'],
    [bytes(0,0,0,0,0x66,0x74,0x79,0x70,0x69,0x73,0x6f,0x6d), 'video/mp4', 'video/mp4'],
    [bytes(0,0,0,0,0x66,0x74,0x79,0x70,0x69,0x73,0x6f,0x6d), 'audio/mp4', 'audio/mp4'],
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
  assert.equal(sniff(bytes(0xff,0xfe,0x00), 'text/plain'), null);
  assert.equal(sniff(bytes(0x61,0x00,0x62), 'text/csv'), null);
});
test('declared MIME must agree with detected bytes; archive containers fail closed', () => {
  const pdf = bytes(0x25,0x50,0x44,0x46,0x2d);
  assert.equal(sniff(pdf, 'image/png'), 'application/pdf');
  assert.notEqual(sniff(pdf, 'image/png'), 'image/png');
  assert.equal(sniff(bytes(0x50,0x4b,0x03,0x04), 'application/zip'), null);
  assert.equal(sniff(bytes(0x50,0x4b,0x03,0x04), 'application/pdf'), null);
  assert.equal(sniff(bytes(), 'text/plain'), 'text/plain');
});
test('size ceiling is 50 MiB and invalid input types fail closed', () => {
  assert.equal(MAX_BYTES, 50 * 1024 * 1024);
  assert.equal(sniff('not bytes', 'text/plain'), null);
  assert.equal(sniff(bytes(0x25,0x50,0x44,0x46,0x2d), null), null);
});
