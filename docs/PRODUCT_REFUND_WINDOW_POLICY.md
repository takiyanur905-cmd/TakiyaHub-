# Product Refund Window

The buyer may submit a refund request for an individual order item through the inclusive deadline of seven calendar days after order creation, using the same Asia/Dhaka local wall-clock time.

The refund request RPC enforces this deadline server-side. A request after the deadline is rejected even if the buyer bypasses the frontend. The runtime test covers both the exact seven-day boundary (accepted) and one second after it (rejected).

This deadline applies to creating a refund request. It does not authorize provider settlement or payout execution; those remain separately gated and fail-closed.
