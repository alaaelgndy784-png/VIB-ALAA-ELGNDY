'use strict';
const {test}=require('node:test'), assert=require('node:assert/strict');
const {replayProduct,plan,summary}=require('./weighted-cost-repair.cjs');
const ts=milliseconds=>({milliseconds});
function fixture(){
 const productId='P',productName='موكا نيكل';
 const line=(quantity,price,field)=>({productId,productName,quantity,[field]:price});
 const doc=(time,items)=>({status:'completed',createdAt:ts(time),items});
 const mv=(time,kind,quantity,balanceAfter,referenceId)=>({productId,productName,branchId:'main',createdAt:ts(time),kind,quantity,balanceAfter,referenceId});
 return {products:{P:{name:productName,purchasePrice:1250,lastPurchaseId:'p2',lastPurchaseAt:ts(3),updatedAt:ts(3)}},
 stock:{main_P:{productId,branchId:'main',quantity:0}},
 purchases:{p1:doc(1,[line(10,1730,'unitCost')]),p2:doc(3,[line(5,1250,'unitCost')])},
 sales:{s1:doc(2,[line(5,1730,'purchasePriceAtSale')]),s2:{...doc(4,[line(5,1250,'purchasePriceAtSale')]),revision:3},s3:doc(5,[line(5,1250,'purchasePriceAtSale')])},
 stockMovements:{p1:mv(1,'purchase',10,10,'p1'),s1:mv(2,'sale',-5,5,'s1'),p2:mv(3,'purchase',5,10,'p2'),s2:mv(4,'sale',-5,5,'s2'),s3:mv(5,'sale',-5,0,'s3')},salesReturns:{}};
}
test('actual reported pattern: two invoices corrected to 1490, history and inventory quantity untouched',()=>{
 const data=fixture(), before=JSON.stringify(data), r=replayProduct('P',data);
 assert.deepEqual(r.sales.map(x=>[x.id,x.next]),[['s2',1490],['s3',1490]]);
 assert.equal(r.product.next,1490);
 assert.equal(r.product.fields.lastPurchaseUnitCost,1250);
 assert.equal(summary([r]).knownProfitChangeCents,-240000);
 assert.equal(JSON.stringify(data),before);
});
test('no guess after a gap or adjustment; zero stock creates a fresh anchor',()=>{
 const d=fixture(); delete d.stockMovements.s1;
 assert.equal(plan(d).length,0);
 const f=fixture(); f.stockMovements.s1.kind='adjustment';
 assert.equal(plan(f).length,0);
});
test('returns, renamed IDs and ambiguous quantities are protected',()=>{
 const d=fixture();d.salesReturns.r={sourceInvoiceId:'s2'};
 assert.deepEqual(replayProduct('P',d).sales.map(x=>x.id),['s3']);
 d.purchases.p2.items[0].productName='different product';
 assert.equal(plan(d).length,0);
 const e=fixture();e.sales.s2.items[0].quantity=4;
 assert.equal(plan(e).length,0);
});
test('cost-only repair is idempotent and a later manual catalog change is not overwritten',()=>{
 const d=fixture(); const rows=plan(d);
 for(const x of rows[0].sales)d.sales[x.id].items[x.index].purchasePriceAtSale=x.next;
 Object.assign(d.products.P,rows[0].product.fields);
 assert.equal(plan(d).length,0);
 const e=fixture();e.products.P.updatedAt=ts(99);
 assert.equal(replayProduct('P',e).product,null);
});
test('latest price alone is not an error when earlier stock is genuinely zero',()=>{
 const f=fixture();
 f.stockMovements.s1.quantity=-10; f.stockMovements.s1.balanceAfter=0;
 f.sales.s1.items[0].quantity=10;
 f.stockMovements.p2.balanceAfter=5;
 f.stockMovements.s2.balanceAfter=0;
 delete f.sales.s3;delete f.stockMovements.s3;
 assert.equal(plan(f).length,0);
});
