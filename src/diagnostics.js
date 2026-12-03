(function(root){
 const events=[];const counts={error:0,rejection:0,resource:0};
 function record(type){counts[type]++;events.push({type,time:new Date().toISOString()});if(events.length>80)events.shift();}
 root.addEventListener('error',e=>record(e.target!==root?'resource':'error'),true);root.addEventListener('unhandledrejection',()=>record('rejection'));
 root.DeadlockDiagnostics={snapshot:()=>({counts:{...counts},recent:events.slice(),online:navigator.onLine}),clear:()=>{events.length=0;for(const k of Object.keys(counts))counts[k]=0;},probe:async cfg=>{if(!cfg?.url||!cfg?.key)return {ok:false,status:'not-configured'};const c=new AbortController(),timer=setTimeout(()=>c.abort(),8000);try{const r=await fetch(cfg.url.replace(/\/$/,'')+'/auth/v1/settings',{headers:{apikey:cfg.key},signal:c.signal,cache:'no-store'});return {ok:r.ok,status:r.status};}catch(e){return {ok:false,status:e.name==='AbortError'?'timeout':'network-error'};}finally{clearTimeout(timer);}}};
})(window);
