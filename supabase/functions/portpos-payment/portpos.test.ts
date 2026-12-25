import { assertEquals, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isAllowedCheckoutUrl, majorToMinor, minorToMajor } from "./portpos.ts";

Deno.test("converts BDT minor units to exact two-decimal provider amount", () => {
  assertEquals(minorToMajor(1), "0.01");
  assertEquals(minorToMajor(125050), "1250.50");
});

Deno.test("parses only bounded decimal provider amounts", () => {
  assertEquals(majorToMinor("1250.50"), 125050);
  assertEquals(majorToMinor("1"), 100);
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
