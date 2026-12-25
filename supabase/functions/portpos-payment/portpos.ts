export function minorToMajor(minor: number): string {
  if (!Number.isSafeInteger(minor) || minor < 10 || minor > 9999999900) throw new Error("Invalid minor-unit amount");
  return (minor / 100).toFixed(2);
}

export function majorToMinor(value: unknown): number {
  if (typeof value !== "string" && typeof value !== "number") throw new Error("Invalid provider amount");
  const text = String(value).trim();
  if (!/^(?:0|[1-9]\d{0,7})(?:\.\d{1,2})?$/.test(text)) throw new Error("Invalid provider amount");
  const [whole, fraction = ""] = text.split(".");
  const minor = Number(whole) * 100 + Number((fraction + "00").slice(0, 2));
  if (!Number.isSafeInteger(minor) || minor < 10 || minor > 9999999900) throw new Error("Invalid provider amount");
  return minor;
}

export function isAllowedCheckoutUrl(value: unknown, mode: "sandbox" | "live"): value is string {
  if (typeof value !== "string") return false;
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" || url.username || url.password) return false;
    const hosts = mode === "live"
      ? new Set(["payment.portpos.com"])
      : new Set(["ppv2.dstpg.com", "ppv2.portpos.com", "payment-sandbox.portpos.com"]);
    return hosts.has(url.hostname);
  } catch {
    return false;
  }
}

export function safeString(value: unknown, min: number, max: number): value is string {
  return typeof value === "string" && value.trim().length >= min && value.trim().length <= max;
}

/** Decide how to handle an invoice response when its conditional DB update did not win. */
export function invoiceResponseRaceOutcome(
  currentStatus: unknown,
  storedInvoiceId: unknown,
  responseInvoiceId: string,
): "already_verified" | "reject" {
  return currentStatus === "verified" && storedInvoiceId === responseInvoiceId
    ? "already_verified"
    : "reject";
}


/** Parse a bounded UTF-8 JSON object; reject arrays, primitives and invalid UTF-8. */
export function parseBoundedObjectJson(bytes: Uint8Array): Record<string, unknown> {
  const parsed: unknown = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new Error("Expected a JSON object");
  }
  return parsed as Record<string, unknown>;
}

/** IPNs may reconcile an invoice whose creation response timed out. */
export function isIpnAttemptEligible(status: unknown): boolean {
  return ["pending", "creating", "failed", "needs_review"].includes(String(status));
}
