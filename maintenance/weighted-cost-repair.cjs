'use strict';
const fs = require('node:fs');
const crypto = require('node:crypto');
const num = x => typeof x === 'number' && Number.isFinite(x) && x >= 0;
const whole = x => Number.isSafeInteger(x);
const stamp = x => typeof x?.toMillis === 'function' ? x.toMillis() : x?.milliseconds;
const equal = (a,b) => num(a) && num(b) && Math.abs(a-b) < 1e-7;
const norm = x => String(x ?? '').trim().normalize('NFKC').replace(/[أإآ]/g,'ا').replace(/ى/g,'ي').replace(/ة/g,'ه').replace(/[\s\p{P}\u064b-\u065f]/gu,'');
const lines = d => Array.isArray(d?.items) && d.items.length ? d.items : [d];
const liveStatus = d => d?.status === 'completed';
const digest = value => crypto.createHash('sha256').update(JSON.stringify(value)).digest('hex');
function replayProduct(pid, data) {
 const products=data.products||{}, p=products[pid], stocks=Object.values(data.stock||{}).filter(s=>s.productId===pid);
 const stock=stocks.find(s=>s.branchId==='main');
 const all=Object.entries(data.stockMovements||{}).filter(([,m])=>m.productId===pid);
 const moves=all.filter(([,m])=>m.branchId==='main').sort((a,b)=>stamp(a[1].createdAt)-stamp(b[1].createdAt)||a[0].localeCompare(b[0]));
 const result={pid,sales:[],product:null,uncertain:0};
 if (!p || !stock || stocks.some(s=>s.branchId!=='main' && s.quantity!==0) || all.some(([,m])=>m.branchId!=='main') || !moves.length || moves.some(([,m])=>!Number.isFinite(stamp(m.createdAt)) || !whole(m.quantity) || !whole(m.balanceAfter))) return result;
 const editedSales=new Set(moves.filter(([,m])=>m.kind==='saleCorrection').map(([,m])=>m.referenceId));
 const returnedSales=new Set(Object.values(data.salesReturns||{}).map(r=>r.sourceInvoiceId));
 let quantity=null, cost=null, lastPurchase=null, lastMove=null;
 for (let i=0;i<moves.length;i++) {
  const [mid,m]=moves[i], time=stamp(m.createdAt), q=m.quantity, after=m.balanceAfter, before=after-q;
  const tied=(i>0&&stamp(moves[i-1][1].createdAt)===time)||(i+1<moves.length&&stamp(moves[i+1][1].createdAt)===time);
  if (quantity!==before || before<0) cost=null;
  if (before===0) cost=null;
  if (tied || before<0 || after<0) {cost=null; quantity=after;lastMove=m;result.uncertain++;continue;}
  const type=m.kind==='purchase'?'purchases':m.kind==='sale'?'sales':null;
  const d=type && (data[type]||{})[m.referenceId];
  const matches=type && d ? lines(d).map((row,index)=>({row,index})).filter(x=>x.row?.productId===pid) : [];
  const item=matches.length===1?matches[0]:null;
  const matched=item && item.row.quantity===Math.abs(q) && norm(item.row.productName) && norm(item.row.productName)===norm(m.productName) && stamp(d.createdAt)===time;
  if (type==='purchases' && q>0 && matched && liveStatus(d) && !(d.revision>0) && num(item.row.unitCost)) {
    const actual=item.row.unitCost;
    if(before===0)cost=actual;
    else if(cost!==null)cost=(before*cost+q*actual)/after;
    lastPurchase={id:m.referenceId,time,actual};
    if(cost===null)result.uncertain++;
  } else if (type==='sales' && q<0 && matched && (liveStatus(d)||d.status==='returned') && !editedSales.has(m.referenceId)) {
    if(cost!==null && liveStatus(d) && !returnedSales.has(m.referenceId) && !(d.partialReturnTotal>0) && !Object.keys(d.partialReturnQuantities||{}).length && !equal(item.row.purchasePriceAtSale,cost)) {
      result.sales.push({id:m.referenceId,index:item.index,legacy:!Array.isArray(d.items)||!d.items.length,quantity:item.row.quantity,old:item.row.purchasePriceAtSale??null,next:cost,invoiceNumber:d.internalNumber??d.invoiceNumber??null});
    } else if(cost===null)result.uncertain++;
  } else {
    cost=null;
    result.uncertain++;
  }
  quantity=after; lastMove=m;
  // A known empty balance is a new starting point on the next genuine purchase.
 }
 // Only correct a live catalog value if the full remaining stock chain and
 // last purchase agree, with no later manual cost change. At zero we preserve
 // the last average as a reference; the next incoming purchase sets a fresh cost.
 if(cost!==null && lastPurchase && quantity===stock.quantity && p.lastPurchaseId===lastPurchase.id &&
    stamp(p.lastPurchaseAt)===lastPurchase.time && norm(p.name)===norm(lastMove.productName) &&
    (stamp(p.updatedAt)===lastPurchase.time || (p.purchaseCostMethod==='weightedAverage' && p.averageCostPurchaseId===lastPurchase.id && !p.averageCostNeedsReview)) &&
    !equal(p.purchasePrice,cost)) {
   result.product={old:p.purchasePrice??null,next:cost,quantity,fields:{purchasePrice:cost,purchaseCostMethod:'weightedAverage',lastPurchaseUnitCost:lastPurchase.actual,averageCostPurchaseId:lastPurchase.id,averageCostNeedsReview:false}};
 }
 return result;
}
function plan(data) {
 return Object.keys(data.products||{}).sort().map(pid=>replayProduct(pid,data)).filter(r=>r.sales.length||r.product);
}
function summary(rows) {
 const sales=rows.flatMap(r=>r.sales);
 return {products:rows.length,catalogChanges:rows.filter(r=>r.product).length,invoiceLines:sales.length,invoices:new Set(sales.map(x=>x.id)).size,
  knownProfitChangeCents:sales.reduce((s,x)=>s+(num(x.old)?Math.round(x.old*x.quantity*100)-Math.round(x.next*x.quantity*100):0),0),
  missingOriginalCost:sales.filter(x=>!num(x.old)).length};
}
// Existing backup is never rewritten; output is an audit only.
if(require.main===module){
 const filename=process.argv[2];
 if(!filename)throw new Error('Usage: node weighted-cost-repair.cjs VIB-BACKUP.json [--details]');
 const raw=JSON.parse(fs.readFileSync(filename,'utf8'));
 if(raw.app!=='VIB Sales'||!raw.collections)throw new Error('Not a VIB Sales backup');
 const rows=plan(raw.collections);
 console.log(JSON.stringify({summary:summary(rows),fingerprint:digest(rows),...(process.argv.includes('--details')?{rows}: {})},null,2));
}
module.exports={replayProduct,plan,summary,digest};
