(function(root){
 const variants={draft:'teamdraft',auction:'teamauction'};
 const parent=id=>Object.keys(variants).find(k=>variants[k]===id)||id;
 const variant=id=>variants[id]||null;
 const formats=id=>['draft','auction','market','sabotage'].includes(id);
 const visible=(id,filter='all')=>parent(id)===id&&(filter==='all'||(filter==='team'?formats(id):!formats(id)));
 const api={parent,variant,formats,visible};if(typeof module!=='undefined')module.exports=api;else root.HubCore=api;
})(globalThis);
