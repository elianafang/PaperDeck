    // Native conference reader. A trusted native host steps through validated
    // Author Console URLs. Nothing is persisted in the publisher's web storage.
    if(location.origin==='https://cmt3.research.microsoft.com'){
      const raw=/*CMT*/;
      const page=JSON.parse(raw);
      if(page.kind==='wait')return '';
      const key=Symbol.for('PaperDeck.CMT.snapshot');
      if(window[key]!==raw){window[key]=raw;return '';}
      if(page.kind==='list'&&!page.partial)return JSON.stringify({sites:page.sites});
      if(page.kind==='empty')return pack([]);
      if(page.kind==='author'||page.kind==='emptyAuthor'){
        const venue=page.site.replace(/([a-z])(20\d\d)$/i,'$1 $2');
        const rows=(page.rows||[]).map(p=>({...p,source:'CMT',console:'cmt:'+page.site,
          status:p.status==='deskRejected'?'rejected':p.status,venue}));
        return JSON.stringify({site:page.site,rows});
      }
      return fail(page.kind==='login'?'请先登录 CMT。':page.kind==='role'?'请切换到 Author Console。':
        page.kind==='selectMine'?'请切换到 My Conferences。':'请清除筛选并显示全部会议和稿件，或打开单场会议的 Author Console。');
    }
    if(location.origin==='https://publishingportal.ieee.org'){
      const result=/*Publishing*/;
      if(!result || result==='loading-pages')return '';
      if(result==='rate-limited')return fail(result);
      if(result==='incomplete')return fail('IEEE 投稿列表未完整加载，已保留原记录。');
      return pack(JSON.parse(result).map(p=>({...p,source:'IEEE'})));
    }
