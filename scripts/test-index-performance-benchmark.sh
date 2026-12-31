#!/usr/bin/env bash
set -euo pipefail
: "${PGPASSWORD:=postgres}"
export PGPASSWORD
log_file="$(mktemp)"
trap 'rm -f "$log_file"' EXIT
psql -X -h 127.0.0.1 -U postgres -d postgres -v ON_ERROR_STOP=1 \
  -f supabase/tests/index_performance_benchmark.sql | tee "$log_file"
grep -q 'INDEXED PLAN: order_items' "$log_file"
grep -q 'INDEXED PLAN: ledger_entries' "$log_file"
grep -q 'INDEXED PLAN: refund_request_items' "$log_file"
grep -q 'NO_INDEX PLAN: order_items' "$log_file"
grep -q 'NO_INDEX PLAN: ledger_entries' "$log_file"
grep -q 'NO_INDEX PLAN: refund_request_items' "$log_file"
grep -q 'BENCHMARK COMPLETE' "$log_file"
indexed_section="$(sed -n '/INDEXED PLAN: order_items/,/NO_INDEX PLAN: order_items/p' "$log_file")"
no_index_section="$(sed -n '/NO_INDEX PLAN: order_items/,$p' "$log_file")"
printf '%s\n' "$indexed_section" | grep -Eq 'Index Scan|Bitmap Index Scan'
printf '%s\n' "$no_index_section" | grep -q 'Seq Scan'
echo "Index-on/index-off disposable PostgreSQL benchmark completed."
