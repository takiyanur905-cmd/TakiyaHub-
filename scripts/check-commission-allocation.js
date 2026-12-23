const fs = require('node:fs');

const migrationPath = 'supabase/migrations/20261221230542_seller_net_payable_accounting.sql';
const source = fs.readFileSync(migrationPath, 'utf8');
const start = source.indexOf('create or replace function public.record_verified_order_payment');
const end = source.indexOf('revoke all on function public.record_verified_order_payment', start);
const fn = start >= 0 && end > start ? source.slice(start, end) : '';
const failures = [];

function allocateLargestRemainder(grosses, commission) {
  const total = grosses.reduce((sum, item) => sum + item.gross, 0n);
  if (total <= 0n || commission < 0n || commission > total) {
    throw new Error('Invalid test vector');
  }
  const shares = grosses.map(item => {
    const product = commission * item.gross;
    return {
      sellerId: item.sellerId,
      gross: item.gross,
      base: product / total,
      remainder: product % total
    };
  });
  const baseTotal = shares.reduce((sum, item) => sum + item.base, 0n);
  const residual = commission - baseTotal;
  const ranked = [...shares].sort((a, b) => {
    if (a.remainder !== b.remainder) return a.remainder > b.remainder ? -1 : 1;
    return a.sellerId.localeCompare(b.sellerId);
  });
  const bonus = new Set(ranked.slice(0, Number(residual)).map(item => item.sellerId));
  return shares.map(item => ({
    sellerId: item.sellerId,
    gross: item.gross,
    commission: item.base + (bonus.has(item.sellerId) ? 1n : 0n)
  }));
}

function assertAllocation(grosses, commission, label) {
  const allocated = allocateLargestRemainder(grosses, commission);
  const totalCommission = allocated.reduce((sum, item) => sum + item.commission, 0n);
  if (totalCommission !== commission) failures.push(label + ': allocated commission does not equal requested commission');
  for (const item of allocated) {
    if (item.commission < 0n || item.commission > item.gross) {
      failures.push(label + ': seller commission is outside seller gross');
    }
  }
}

if (!fn.includes('remainder_numerator desc,seller_id')) failures.push('SQL does not rank fractional remainders with deterministic seller tie-break');
if (!fn.includes('row_number() over (order by remainder_numerator desc,seller_id)')) failures.push('SQL row-number allocation ranking missing');
if (!fn.includes('base_net + case when remainder_rank<=residual_minor_units then 1 else 0 end')) failures.push('SQL does not distribute Seller NET residual minor units one-by-one');
if (!fn.includes("raise exception 'Allocated Seller NET exceeds seller gross'")) failures.push('SQL per-seller Seller NET safety guard missing');
if (fn.includes('if v_seller_index=v_seller_count then')) failures.push('Old last-seller remainder allocation remains');
if (!fn.includes('values(v_tx_id,v_seller_account,0,v_seller.seller_net_minor)')) failures.push('Seller Payable must be credited with allocated Seller NET');
if (!fn.includes('values(v_tx_id,v_retained,0,p_amount_minor-p_commission_minor)')) failures.push('Any future residual must be credited to the unclassified liability account');
if (fn.includes("where code='4000'")) failures.push('Seller NET migration must not recognize Marketplace commission revenue');
if (!fn.includes("auth.jwt()->>'role'")) failures.push('Trusted payment RPC must validate the service_role JWT claim');

assertAllocation([{sellerId:'a',gross:100n},{sellerId:'b',gross:100n},{sellerId:'c',gross:1n}], 50n, 'small final seller');
assertAllocation([{sellerId:'a',gross:1n},{sellerId:'b',gross:1n},{sellerId:'c',gross:1n}], 2n, 'near-total commission');
assertAllocation([{sellerId:'a',gross:5n}], 5n, 'single seller full commission');
assertAllocation([{sellerId:'a',gross:5n},{sellerId:'b',gross:9n}], 0n, 'zero commission');

function enumerate(prefix, remaining) {
  if (remaining === 0) {
    const total = prefix.reduce((sum, n) => sum + n, 0);
    for (let commission = 0; commission <= total; commission++) {
      const gross = prefix.map((n, i) => ({sellerId:String.fromCharCode(97+i),gross:BigInt(n)}));
      assertAllocation(gross, BigInt(commission), 'exhaustive ' + prefix.join(',') + '/' + commission);
    }
    return;
  }
  for (let n = 1; n <= 5; n++) enumerate([...prefix,n],remaining-1);
}
for (let count = 1; count <= 4; count++) enumerate([],count);

if (failures.length) {
  console.error('Commission allocation checks failed:');
  for (const failure of failures.slice(0, 20)) console.error(' - ' + failure);
  process.exit(1);
}
console.log('Seller NET allocation checks passed: deterministic largest-remainder distribution, exact totals, per-seller caps, liability-only residual posting, and no Marketplace revenue recognition. Source-contract/property checks only; PostgreSQL execution is still required.');
