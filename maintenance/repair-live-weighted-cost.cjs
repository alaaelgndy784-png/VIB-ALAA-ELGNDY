'use strict';
// Run under authorized Firebase Admin credentials only. Dry run by default.
// No credentials or customer/invoice data are written to logs.
const {replayProduct,plan,summary,digest}=require('./weighted-cost-repair.cjs');
const {initializeApp,applicationDefault}=require('firebase-admin/app');
const {getFirestore,FieldValue}=require('firebase-admin/firestore');
const project='vib-sales';
initializeApp({credential:applicationDefault(),projectId:project});
const db=getFirestore(), cols=['products','stock','purchases','sales','salesReturns','stockMovements'];
const map=snap=>Object.fromEntries(snap.docs.map(d=>[d.id,d.data()]));
async function dataFromServer(){
 const shots=await Promise.all(cols.map(k=>db.collection(k).get()));
 return Object.fromEntries(cols.map((k,i)=>[k,map(shots[i])]));
}
async function applyProduct(expected){
 return db.runTransaction(async tx=>{
  const pid=expected.pid;
  const pref=db.collection('products').doc(pid);
  const [product,stocks,moves]=await Promise.all([
   tx.get(pref),
   tx.get(db.collection('stock').where('productId','==',pid)),
   tx.get(db.collection('stockMovements').where('productId','==',pid))
  ]);
  const data={products:product.exists?{[pid]:product.data()}:{},stock:map(stocks),stockMovements:map(moves),purchases:{},sales:{},salesReturns:{}};
  const refs=new Map();
  for(const m of Object.values(data.stockMovements)){
   const col=m.kind==='purchase'?'purchases':m.kind==='sale'?'sales':null;
   if(col&&typeof m.referenceId==='string'&&m.referenceId&&!m.referenceId.includes('/')){
    const ref=db.collection(col).doc(m.referenceId);refs.set(ref.path,ref);
   }
  }
  const snapshots=refs.size?await tx.getAll(...refs.values()):[];
  for(const s of snapshots)if(s.exists)data[s.ref.parent.id][s.id]=s.data();
  // Load return references for all sales in this chain. A concurrent return
  // creates a stock movement and invalidates this transaction's query.
  const saleIds=Object.keys(data.sales);
  for(let i=0;i<saleIds.length;i+=30){
   const shot=await tx.get(db.collection('salesReturns').where('sourceInvoiceId','in',saleIds.slice(i,i+30)));
   Object.assign(data.salesReturns,map(shot));
  }
  const actual=replayProduct(pid,data);
  if(digest(actual)!==digest(expected))throw new Error('Data changed after confirmation; run a new audit. No changes in this product transaction.');
  const sales=new Map();
  for(const correction of actual.sales){
   const d=data.sales[correction.id], row=correction.legacy?d:d.items[correction.index];
   if((row.purchasePriceAtSale??null)!==correction.old||row.productId!==pid||row.quantity!==correction.quantity)
    throw new Error('Original line no longer matches');
   if(correction.legacy)sales.set(correction.id,{purchasePriceAtSale:correction.next});
   else {
    const items=sales.get(correction.id)?.items??d.items.map(x=>({...x}));
    items[correction.index]={...items[correction.index],purchasePriceAtSale:correction.next};
    sales.set(correction.id,{items});
   }
  }
  // Only the item cost snapshot is changed. No total, receipt, account, quantity,
  // sales/purchase price, revision, stock movement or stock doc is written.
  for(const [id,patch] of sales)tx.update(db.collection('sales').doc(id),patch);
  if(actual.product)tx.update(pref,{...actual.product.fields,updatedAt:FieldValue.serverTimestamp()});
  const auditRef=db.collection('settings').doc('weightedCostRepair_'+digest(actual).slice(0,32));
  tx.create(auditRef,{kind:'weightedCostRepair',productId:pid,sales:actual.sales,catalog:actual.product,createdAt:FieldValue.serverTimestamp()});
  return actual.sales.length;
 });
}
async function main(){
 const rows=plan(await dataFromServer()), fingerprint=digest(rows);
 console.log(JSON.stringify({summary:summary(rows),fingerprint},null,2));
 const args=process.argv.slice(2);
 if(!args.includes('--apply'))return;
 const approved=args.find(a=>a.startsWith('--confirm='));
 if(approved!=='--confirm='+fingerprint)throw new Error('Live plan fingerprint must be explicitly confirmed; no writes.');
 let done=0;
 for(const row of rows){
  await applyProduct(row);
  done++;
  console.log('Verified repair transaction '+done+'/'+rows.length);
 }
 const remaining=plan(await dataFromServer());
 console.log(JSON.stringify({remaining:summary(remaining),fingerprint:digest(remaining)},null,2));
 if(remaining.length)throw new Error('Remaining verified cost corrections require another review (data may have changed).');
}
main().catch(e=>{
 // Do not expose private fields or credentials in public CI logs.
 console.error('Cost repair stopped:',e.code??e.message);
 process.exitCode=1;
});
