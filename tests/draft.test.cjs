const {test}=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');const src=fs.readFileSync('index.html','utf8');const logic=src.match(/<script id="logic">([\s\S]*?)<\/script>/)[1];const ui=src.match(/<script id="ui">([\s\S]*?)<\/script>/)[1];
test('both scripts parse',()=>{new vm.Script(logic);new vm.Script(ui)});
const c=vm.createContext({});vm.runInContext(logic+'\nsetCatalog([1,2,3,4].map(t=>({id:String(t),tier:t,price:TIER_PRICE[t]})))',c);
test('tier toggle and no clear',()=>{assert.equal(vm.runInContext('JSON.stringify(toggleDraftTier([4],3))',c),'[4,3]');assert.equal(vm.runInContext('JSON.stringify(toggleDraftTier([4,3],4))',c),'[3]');assert.match(ui,/const pickTier = t => setTiers/);});
test('mixed and same tier metadata',()=>{assert.equal(vm.runInContext('draftTier(["4","3","2"])',c),0);assert.equal(vm.runInContext('draftTier(["4"])',c),4)});
test('balance unchanged',()=>assert.equal(vm.runInContext('tierForRound({mode:"balance",order:"cycle"},3)',c),3));
test('chaos has no fixed tier',()=>assert.equal(vm.runInContext('tierForRound({mode:"chaos"},3)',c),null));
