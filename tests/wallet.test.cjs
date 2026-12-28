const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm');
const html=fs.readFileSync('assets/index.html','utf8');
class E{constructor(){this.children=[];this.value='';this.textContent='';this.hidden=false;this.events={};this.dataset={}}addEventListener(n,f){this.events[n]=f}setAttribute(n,v){this[n]=v}replaceChildren(...kids){this.children=[...kids]}append(...kids){this.children.push(...kids)}reset(){els.recipient.value='';els.amount.value=''}fire(n){this.events[n]({preventDefault(){}})}}
const els=Object.fromEntries([...html.matchAll(/id="([^"]+)"/g)].map(m=>[m[1],new E()]));
const document={getElementById:id=>els[id],querySelectorAll:()=>[],createTextNode:t=>t,createElement:()=>new E()};
const ctx=vm.createContext({document,Intl,console});vm.runInContext(html.match(/<script>([\s\S]+)<\/script>/)[1],ctx);
const qty=()=>els.balance.children[0];
els.transfer.fire('submit');assert(els.error.textContent.includes('اختر'));
els.recipient.value='T001';els.amount.value='١٢٥٫٥٠';els.transfer.fire('submit');assert.equal(els.reviewAmount.textContent,'125.50 نقطة');
els.confirm.fire('click');assert(qty().includes('4,874.50'));els.confirm.fire('click');assert(qty().includes('4,874.50'));
els.historyTab.fire('click');assert.equal(els.history.children.length,1);assert.equal(els.history.children[0].children[2].textContent,'− 125.50');
els.reset.fire('click');assert(qty().includes('5,000.00'));
els.transferTab.fire('click');els.recipient.value='T002';els.amount.value='9000';els.transfer.fire('submit');assert(els.error.textContent.includes('غير كافية'));
els.amount.value='-3';els.transfer.fire('submit');assert(els.error.textContent.includes('موجب'));
els.amount.value='0.001';els.transfer.fire('submit');assert(els.error.textContent.includes('موجب'));
els.amount.value='25';els.transfer.fire('submit');els.cancel.fire('click');els.confirm.fire('click');assert(qty().includes('5,000.00'));
assert(!/https?:\/\//.test(html));assert(html.includes('محاكاة تدريبية فقط'));assert(html.includes('data:image/png;base64,'));assert(html.includes('لم يحدث أي تحويل مالي حقيقي'));console.log('PASS: offline simulated workflow and branded training UI');
