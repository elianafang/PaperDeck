'use strict';
const origins = new Map([['https://openreview.net','OpenReview'],
  ['https://ieee.submission.researchexchange.com','IEEE'],
  ['https://whereismypaper.bmj.com','BMJ'],
  ['https://www.frontiersin.org','Frontiers'],
  ['https://webapps.elsevier.cn','Elsevier']]);
browser.runtime.onMessage.addListener(async (request,sender)=>{
  if (!sender.tab || sender.frameId!==0 || sender.id!==browser.runtime.id || request?.type!=='import') return {ok:false};
  const url=new URL(sender.url),source=origins.get(url.origin);
  if (!source || url.username || url.password || request.source!==source ||
      (source==='BMJ'&&!/^\/manuscript-details(?:\/[a-z0-9][a-z0-9._-]{1,79})?\/?$/i.test(url.pathname)) ||
      (source==='Frontiers'&&!/^\/my-frontiers\/(?:overview|(?:my-)?submissions)\/?$/.test(url.pathname)) ||
      (source==='Elsevier'&&url.pathname!=='/st-wechat/manuscript-status') ||
      (source==='IEEE'&&!/^\/submission\/dashboard\/?$/.test(url.pathname)) ||
      !Array.isArray(request.rows)||request.rows.length>5000) return {ok:false};
  const allowed=['source','title','number','publication','status','submittedAt','submittedOn','authors',
    'correspondingAuthors','firstAuthor','correspondingAuthor','board','console','venue','overallAssessments','averageRating'];
  if(request.rows.some(row=>row?.source!==source||typeof row.title!=='string'||!row.title.trim()))
    return {ok:false,reason:'invalid'};
  const rows=request.rows.map(row=>{
    return Object.fromEntries(allowed.filter(k=>Object.hasOwn(row,k)).map(k=>[k,row[k]]));
  });
  return browser.runtime.sendNativeMessage('app.paperdeck.mobile',{source,payload:JSON.stringify({rows})});
});
