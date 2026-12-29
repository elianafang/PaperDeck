// Invoked in a separate official WebView. The app bridge exists only in the dashboard.
// Reuse the Mac client's page checks, agreement targets and submission guard.
(input => {
  'use strict';
  const report=(kind,fields={})=>JSON.stringify({kind,...fields});
  if (self!==top || location.origin!=='https://webapps.elsevier.cn' ||
      location.username || location.password ||
      !/^\/st-wechat\/manuscript-(query|status)$/.test(location.pathname)) return report('blocked');
  if(document.readyState==='loading')return report('waiting');
  const {phase,values,consent}=input;
  const state=(()=>{
    /*MAC_PROBE*/
  })();
  if(state.startsWith('limit:')||state.startsWith('error:'))
    return report(state.slice(0,5),{message:state.slice(6,606)});
  if(state.startsWith('{')){
    const data=JSON.parse(state);
    if(data.error)return report(/限流|频繁/.test(data.error)?'limit':'error',{message:data.error});
    const ids=new URL(location.href).searchParams.getAll('id');
    const id=ids.length===1 && /^[a-zA-Z0-9_-]{1,160}$/.test(ids[0])?ids[0]:'';
    return report('result',{paper:data.paper,id});
  }
  if(state!=='form' && state!=='ready')return report(state);
  if(phase==='direct')return report('expired');
  if(phase==='sent'||(phase==='filled'&&state!=='ready'))return report('waiting');
  if(phase==='filled')return report('ready');
  if(!['fill','submit'].includes(phase)||!Array.isArray(values)||values.length!==3||
      !values.every(x=>typeof x==='string'&&x.trim())||consent!==true)return report('blocked');
  const terms=/*MAC_TERMS*/, privacy=/*MAC_PRIVACY*/;
  return report((()=>{
    /*MAC_SUBMIT*/
  })());
})