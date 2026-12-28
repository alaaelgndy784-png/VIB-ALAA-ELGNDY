const assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm');
const html=fs.readFileSync('assets/index.html','utf8');
class E{constructor(){this.children=[];this.value='';this.textContent='';this.hidden=false;this.events={};this.dataset={}}addEventListener(n,f){this.events[n]=f}setAttribute(n,v){this[n]=v}replaceChildren(...kids){this.children=[...kids]}append(...kids){this.children.push(...kids)}reset(){els.recipient.value='';els.amount.value=''}fire(n){this.events[n]({preventDefault(){}})}}
const els=Object.fromEntries([...html.matchAll(/id="([^"]+)"/g)].map(m=>[m[1],new E()]));
const document={getElementById:id=>els[id],querySelectorAll:()=>[],createTextNode:t=>t,createElement:()=>new E()};
const ctx=vm.createContext({document,Intl,console,window:{location:{href:''}}});vm.runInContext(html.match(/<script>([\s\S]+)<\/script>/)[1],ctx);
const qty=()=>els.balance.children[0];
els.transfer.fire('submit');assert(els.error.textContent.includes('رقم موبايل'));
els.recipient.value='01000000000';els.amount.value='١٢٥٫٥٠';els.transfer.fire('submit');assert.equal(els.reviewAmount.textContent,'125.50 جنيه');assert.equal(els.reviewRecipient.textContent,'01000000000');
els.confirm.fire('click');assert(els.doneText.textContent.includes('تمت محاكاة تحويل 125.50 جنيه إلى رقم 01000000000'));assert(qty().includes('99,874.50'));els.confirm.fire('click');assert(qty().includes('99,874.50'));
els.historyTab.fire('click');assert.equal(els.history.children.length,1);assert.equal(els.history.children[0].children[2].textContent,'− 125.50');assert(els.history.children[0].children[1].children[0].textContent.includes('محاكاة إلى رقم 01000000000'));
els.reset.fire('click');assert(qty().includes('100,000.00'));
els.transferTab.fire('click');els.recipient.value='01100000000';els.amount.value='900000';els.transfer.fire('submit');assert(els.error.textContent.includes('غير كافية'));
els.amount.value='-3';els.transfer.fire('submit');assert(els.error.textContent.includes('موجب'));
els.amount.value='0.001';els.transfer.fire('submit');assert(els.error.textContent.includes('موجب'));
els.amount.value='25';els.transfer.fire('submit');els.cancel.fire('click');els.confirm.fire('click');assert(qty().includes('100,000.00'));
els.recipient.value='01000000000';els.amount.value='١٬٢٥٠٫٥٠';els.transfer.fire('submit');els.confirm.fire('click');
assert.equal(els.note.value,'');els.note.value='ملاحظة خاصة';els.saveNote.fire('click');
assert(els.noteStatus.textContent.includes('تم حفظ'));
els.historyTab.fire('click');assert.equal(els.history.children.length,1);
assert(els.history.children[0].children[1].children[2].textContent.includes('ملاحظة خاصة'));
assert(!html.includes('walletlab://test-sms'));assert(!html.includes('smsDraft'));
const balanceBeforeOfficial=qty(), historyBeforeOfficial=els.history.children.length;
els.officialWallet.fire('click');assert.equal(ctx.window.location.href,'walletlab://official-wallet');assert.equal(qty(),balanceBeforeOfficial);assert.equal(els.history.children.length,historyBeforeOfficial);
assert(html.includes('لا تستطيع تأكيد الاستلام'));
assert(!/https?:\/\//.test(html));assert(html.includes('محاكاة تدريبية فقط'));assert(html.includes('data:image/png;base64,'));assert(html.includes('لم يحدث أي تحويل مالي حقيقي'));console.log('PASS: offline simulated workflow and branded training UI');

const java=fs.readFileSync('src/com/alaa/walletlabdemo/MainActivity.java','utf8');assert(!java.includes('ACTION_SENDTO'));assert(!java.includes('smsto'));assert(java.includes('Intent.ACTION_DIAL'));
