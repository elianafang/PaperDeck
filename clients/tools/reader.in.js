(() => {
  const fail = error => JSON.stringify({limited:/rate-limited/.test(error),retry:String(error).split('rate-limited:')[1]||'',error:/rate-limited/.test(error)?'平台暂时限流，请稍后再试。':error});
  const pack = rows => JSON.stringify({rows});
  try {
    /*NativePortals*/
    if(location.origin==='https://ieee.submission.researchexchange.com' && location.pathname.startsWith('/submission/dashboard')){
      const result=/*IEEE*/;
      if(result==='rate-limited')return fail(result);
      if(!result || result.startsWith('filtered:'))return '';
      return pack(JSON.parse(result).map(({title,number,publication,status,submittedAt,overview,authors,correspondingAuthors})=>
        ({source:'IEEE',title,number,publication,status,submittedAt,authors,correspondingAuthors,
          board:overview?.match(/^https:\/\/ieee\.submission\.researchexchange\.com\/submission\/submissionBoard\/([a-zA-Z0-9_-]+)\//)?.[1]})));
    }
    if (['https://link.springernature.com','https://my-profile.springernature.com'].includes(location.origin)) {
      const result=/*Springer*/;
      if (!result) return '';
      if (result==='incomplete') return fail('Springer Nature 投稿列表未完整加载，已保留原记录。');
      if (result==='rate-limited') return fail(result);
      return pack(JSON.parse(result).map(row=>({...row,source:'Springer Nature'})));
    }
    if(['https://mc.manuscriptcentral.com','https://whereismypaper.bmj.com','https://rp.tandfonline.com','https://authors.wiley.com','https://www.frontiersin.org'].includes(location.origin)){
      const bmjJob='__RUN_ID__';
      const scholarOneSite='__SCHOLAR_SITE__';
      const scholarOneRun='__SCHOLAR_MODE__'==='sync'?bmjJob:'';
      const source=location.hostname==='mc.manuscriptcentral.com'?'ScholarOne':location.hostname==='whereismypaper.bmj.com'?'BMJ':location.hostname==='www.frontiersin.org'?'Frontiers':location.hostname==='rp.tandfonline.com'?'Taylor & Francis':'Wiley';
      const result=/*Publisher*/;
      if(source==='ScholarOne'){
        if(result==='wrong-site')return fail('期刊与所选站点不符，请重新连接。');
        if(result==='wrong-role'||result==='not-list'||!result&&!scholarOneRun)
          return fail('请登录对应期刊，在 Author → Submitted Manuscripts 中读取。');
      }
      if(result==='signin')return fail('请登录 BMJ 的 ORCID 账号，或按稿号查询。');
      if(source==='BMJ' && !result && !location.pathname.startsWith('/manuscript-details'))
        return fail('输入稿号或使用 ORCID 登录，看到结果后再读取。');
      if(!result)return '';
      if(result==='incomplete')return fail(source+' 列表有筛选、分页或缺失字段，已保留原记录。');
      if(result==='rate-limited')return fail(result);
      return pack(JSON.parse(result).map(row=>({...row,source})));
    }
    if(['https://webapps.elsevier.cn','https://www.editorialmanager.com'].includes(location.origin)){
      const result=/*Elsevier*/;
      if(!result)return location.origin==='https://webapps.elsevier.cn'?fail('请先完成官网验证，看到稿件详情后再读取。'):'';
      const data=JSON.parse(result);
      if(data.error?.includes("限流"))return fail("rate-limited");
      if(data.verification)return JSON.stringify({error:data.error,verification:true});
      return data.error?fail(data.error):pack((data.papers || [data.paper]).map(p=>({...p,source:'Elsevier'})));
    }
    if(location.origin!=='https://openreview.net')return fail('请先在官方页面登录，再返回投稿列表。');
    const slot=Symbol.for('PaperDeck.refresh.'+'__RUN_ID__');
    if(window[slot])return window[slot].result;
    const job=window[slot]={result:''};
    const venues=new Map();
    for(const a of [location,...document.querySelectorAll('a[href]')]){
      let url;try{url=new URL(a.href);}catch{continue;}
      const id=url.searchParams.get('id');
      if(url.origin!==location.origin||url.pathname!=='/group'||!id?.endsWith('/Authors'))continue;
      const label=(a.textContent||'').trim().replace(/\s+Authors$/i,'') || id.split('/').slice(0,-1).join(' ');
      venues.set(id,label.replace(/TheWebConf/gi,'WWW'));
      if(a===location)break;
    }
    if(!venues.size)return fail('请先登录，再打开含有 Authors 的首页或作者控制台。');
    async function readVenue(consoleID){
      /*OpenReview*/
    }
    (async()=>{
      const rows=[];
      for(const [id,venue] of venues){
        const data=JSON.parse(await readVenue(id));
        if(data.error)return fail(data.error);
        for(const paper of data.papers)rows.push({...paper,source:'OpenReview',console:id,venue});
      }
      return pack(rows);
    })().then(result=>job.result=result).catch(()=>job.result=fail('读取失败，请检查登录状态。'));
    return '';
  }catch{return fail('请确认当前为官网的投稿列表。');}
})()
