(function(root){
 const modes={draft:'Слепой драфт · случайные карты',auction:'Аукцион · закрытые ставки',sealed:'Закрытый аукцион',market:'Чёрный рынок',sabotage:'Саботаж',risk:'Контракт риска',budget:'Бюджетный билд · выбор из трёх',veto:'Запретный драфт',guess:'Угадай предмет · по иконке',cards:'Челлендж-карточки · выбор из трёх',roulette:'Рулетка героев · распределение'};
 const normalizeCode=s=>String(s||'').trim().toUpperCase();
 const validCode=s=>/^[A-F0-9]{32}$/.test(normalizeCode(s));
 const packDeck=items=>items.filter(i=>[800,1600,3200,6400].includes(i.price)&&i.id!=null&&i.name?.ru).map(i=>({id:String(i.id),name:i.name.ru,price:i.price})).slice(0,700);
 const current=r=>r?.phase==='play'?r.members[(r.mode==='veto'?Math.floor(r.state.step/2)+r.state.step%2:r.state.step)%r.members.length]:null;
 const defaultConfig=()=>({capacity:6,rounds:3,budget:12000,tiers:[1,2,3,4],public:false});
 const toggleTier=(tiers,t)=>tiers.includes(t)?tiers.length>1?tiers.filter(x=>x!==t):tiers:tiers.concat(t).sort();
 const api={modes,normalizeCode,validCode,packDeck,current,defaultConfig,toggleTier};if(typeof module!=='undefined')module.exports=api;else root.Online8=api;
})(globalThis);
