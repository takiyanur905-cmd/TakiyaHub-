import { assertEquals, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isAllowedCheckoutUrl, majorToMinor, minorToMajor, parseBoundedObjectJson } from "./portpos.ts";

Deno.test("converts BDT minor units to exact two-decimal provider amount", () => {
  assertEquals(minorToMajor(10), "0.10");
  assertEquals(minorToMajor(125050), "1250.50");
  assertEquals(minorToMajor(9999999900), "99999999.00");
  assertThrows(() => minorToMajor(1));
  assertThrows(() => minorToMajor(9999999901));
});

Deno.test("parses only bounded decimal provider amounts", () => {
  assertEquals(majorToMinor("1250.50"), 125050);
  assertEquals(majorToMinor("1"), 100);
  assertEquals(majorToMinor("0.10"), 10);
  assertThrows(() => majorToMinor("0.01"));
  assertThrows(() => majorToMinor("99999999.01"));
  assertThrows(() => majorToMinor("1.001"));
  assertThrows(() => majorToMinor("-1.00"));
  assertThrows(() => majorToMinor("1e3"));
});

Deno.test("rejects non-HTTPS and non-PortPos checkout destinations", () => {
  assertEquals(isAllowedCheckoutUrl("https://payment-sandbox.portpos.com/v2/invoice/x", "sandbox"), true);
  assertEquals(isAllowedCheckoutUrl("https://payment.portpos.com/v2/invoice/x", "live"), true);
  assertEquals(isAllowedCheckoutUrl("http://payment.portpos.com/x", "live"), false);
  assertEquals(isAllowedCheckoutUrl("https://evil.example/x", "sandbox"), false);
});

import { invoiceResponseRaceOutcome } from "./portpos.ts";

Deno.test("IPN winning the race cannot be downgraded by a later invoice response", () => {
  assertEquals(invoiceResponseRaceOutcome("verified", "inv-123", "inv-123"), "already_verified");
});

Deno.test("invoice response race rejects mismatched or non-verified attempt states", () => {
  assertEquals(invoiceResponseRaceOutcome("pending", "inv-123", "inv-123"), "reject");
  assertEquals(invoiceResponseRaceOutcome("failed", "inv-123", "inv-123"), "reject");
  assertEquals(invoiceResponseRaceOutcome("verified", "inv-other", "inv-123"), "reject");
  assertEquals(invoiceResponseRaceOutcome("creating", null, "inv-123"), "reject");
});


Deno.test("checkout JSON parser accepts an object and rejects arrays or primitives", () => {
  assertEquals(parseBoundedObjectJson(new TextEncoder().encode('{"order_id":"x"}')).order_id, "x");
  for (const invalid of ["[]", "null", "true", '"text"']) {
    let threw = false;
    try { parseBoundedObjectJson(new TextEncoder().encode(invalid)); } catch { threw = true; }
    assertEquals(threw, true);
  }
});

Deno.test("checkout JSON parser rejects invalid UTF-8 and malformed JSON", () => {
  let invalidUtf8 = false;
  try { parseBoundedObjectJson(new Uint8Array([0xc3, 0x28])); } catch { invalidUtf8 = true; }
  assertEquals(invalidUtf8, true);
  let malformed = false;
  try { parseBoundedObjectJson(new TextEncoder().encode('{"order_id":')); } catch { malformed = true; }
  assertEquals(malformed, true);
});

import { isIpnAttemptEligible } from "./portpos.ts";

Deno.test("IPN can reconcile uncertain needs_review attempts but rejects terminal states", () => {
  assertEquals(isIpnAttemptEligible("needs_review"), true);
  assertEquals(isIpnAttemptEligible("pending"), true);
  assertEquals(isIpnAttemptEligible("creating"), true);
  assertEquals(isIpnAttemptEligible("failed"), true);
  assertEquals(isIpnAttemptEligible("verified"), false);
  assertEquals(isIpnAttemptEligible("expired"), false);
  assertEquals(isIpnAttemptEligible("cancelled"), false);
  assertEquals(isIpnAttemptEligible(null), false);
});
