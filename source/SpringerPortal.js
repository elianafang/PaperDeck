(() => {
  // The author dashboard links out to several editorial systems. Read only
  // Submitted, never the Published tab, editor tasks or personal profile data.
  const page = location.origin + location.pathname.replace(/\/+$/, '');
  if (window !== window.top || location.username || location.password ||
      !/^https:\/\/(?:link\.springernature\.com\/home|my-profile\.springernature\.com(?:\/(?:home|research|your-research))?)$/.test(page)) return '';
  const text = el => (el?.innerText || el?.textContent || '').replace(/\s+/g,' ').trim();
  const visible = el => !!el?.getClientRects().length && !el.closest('[hidden],[aria-hidden=true]');
  const all = (el, q) => [...el.querySelectorAll(q)].filter(visible);
  const main = document.querySelector('main,[role=main]') || document.body;
  if (!main) return '';
  if (/too many requests|rate limit exceeded/i.test(text(main))) return 'rate-limited';
  const tab = all(main,'[role=tab],a,button').find(el => /^Submitted(?:\s*\(?\d+\)?)?$/i.test(text(el)));
  if (!tab && !main.querySelector('[data-submission-id],[data-manuscript-id],#submitted,[data-test="submitted"]')) {
    const login = all(document,'a[href]').find(link => /^(?:sign in|log in)(?: to springer nature)?$/i.test(text(link)) &&
      /^https:\/\/(?:idp\.springernature\.com\/auth\/|link\.springernature\.com\/(?:login|oauth)(?:[/?]|$))/.test(link.href));
    // A signed-out landing page can already say “Your research”.
    const research = location.hostname==='my-profile.springernature.com' &&
      all(document,'a[href]').find(a => /^your research$/i.test(text(a)) &&
        /^https:\/\/(?:link\.springernature\.com\/home|my-profile\.springernature\.com\/(?:research|your-research))\/?$/.test(a.href) && a.href!==location.href);
    const entry = login || research;
    if (entry && !/your submissions|submitted manuscripts|my submissions|no submissions/i.test(text(main))) {
      if (!window.__pdLoginOpened) {
        window.__pdLoginOpened=true;
        location.assign(entry.href);
      }
      return '';
    }
    if (!/your research|your submissions|submitted manuscripts|my submissions/i.test(text(main))) return '';
  }
  const panel = tab && document.getElementById(tab.getAttribute('aria-controls') || '__missing');
  if (tab && (tab.getAttribute('aria-selected')==='false' || (panel && !visible(panel)))) {
    if (!window.__pdSubmitted && (tab.tagName!=='A' || new URL(tab.href).origin===location.origin)) {
      window.__pdSubmitted=true;
      tab.click();
    }
    return '';
  }
  const root = panel || all(main,'[role=tabpanel],#submitted,[data-test="submitted"]')[0] || main;
  if (!visible(root) || root.matches('[aria-busy=true]') || all(root,'[aria-busy=true]').length) return '';
  const more = all(root,'button').find(b => !b.form && !b.disabled && b.getAttribute('aria-disabled')!=='true' &&
    /^(?:show|load|view) more(?: submissions| manuscripts)?$/i.test(text(b)));
  if (more) {
    const count = text(root).length;
    if (window.__pdMoreCount!==count) {
      window.__pdMoreCount=count;
      more.click();
    }
    return '';
  }
  const statusPattern = /^(?:submission (?:received|complete|in progress|being processed)|submitted|under review|in review|peer review|reviewers? (?:invited|assigned|accepted|reports? received)|editor (?:invited|assigned|appointed)|with editor|editorial (?:assessment|review|decision)|technical check|quality check|initial (?:checks?|assessment)|revision(?:s)? (?:requested|required|submitted|received)|(?:minor|major) revisions?|resubmitted|awaiting decision|decision (?:in process|made|sent)|action required|accepted|published|in production|rejected|declined|withdrawn|desk reject(?:ed)?|transferred)\b/i;
  const attr = (node, key) => node.getAttribute('data-'+key) || text(node.querySelector(
    '[data-test="'+key+'"],[data-testid="'+key+'"],[class*="__'+key+'"],[class~="'+key+'"]'));
  const rows = new Map();
  let incomplete = false;
  const containers = new Set(all(root,'article,li,tr,[data-submission-id],[data-manuscript-id],[data-test="submission"],[class*="submission-card"],[class*="c-card"]'));
  for (const title of all(root,'h2,h3,h4,h5,a[href*="/submission/"],a[href*="/submissions/"]')) {
    for(let n=title.parentElement;n && n!==root;n=n.parentElement) {
      if (n.querySelectorAll('h2,h3,h4,h5').length>1) break;
      if (n.innerText.split(/\n+/).some(s=>statusPattern.test(s.trim())) || attr(n,'status')) {containers.add(n);break;}
    }
  }
  for (const card of containers) {
    if (card.closest('[id="published"],[data-test="published"]') || card.querySelector('article, tr,[data-test="submission"]')) continue;
    const lines = card.innerText.split(/\n+/).map(s=>s.trim()).filter(Boolean);
    const field = pattern => {
      const i=lines.findIndex(s=>pattern.test(s));
      return i<0 ? '' : lines[i].replace(pattern,'').trim() || lines[i+1] || '';
    };
    const status = (attr(card,'submission-status') || attr(card,'status') ||
      field(/^(?:current |submission )?status\s*(?:[:：]\s*|$)/i) || lines.find(s=>statusPattern.test(s)) || '').replace(/^(?:submission )?status:\s*/i,'');
    if (/^draft|^incomplete submission/i.test(status)) continue;
    const title = attr(card,'manuscript-title') || attr(card,'submission-title') || attr(card,'title') ||
      text(card.querySelector('h2,h3,h4,h5,a[href*="/submission/"],a[href*="/submissions/"],td a'));
    const number = attr(card,'manuscript-id') || attr(card,'submission-id') ||
      field(/^(?:manuscript|submission|article)\s*(?:ID|number|no\.?|#)\s*[:：#]?\s*/i);
    const publication = (attr(card,'journal-title') || attr(card,'journal-name') || attr(card,'journal') ||
      field(/^(?:journal(?: name)?\s*[:：]|submitted to\b|in journal\b)\s*/i) ||
      text(card.querySelector('a[href*="/journal/"],[data-test="journal-link"],[class*="journal-name"],[class*="journal-title"]'))).replace(/^(?:journal:\s*|submitted to\s+)/i,'');
    if (!status || !title || status===title || !publication) {
      if (number || (title && (publication || status)) || (publication && status)) incomplete=true;
      continue;
    }
    const date = attr(card,'submission-date') || field(/^(?:submitted on|submission date|date submitted|submitted:)\s*[:：]?\s*/i)
      || card.querySelector('time[datetime]')?.dateTime;
    const submittedAt=Date.parse(date)/1000;
    const key=publication+'|'+(number || title);
    const row={title, publication, status, number:number || 'pending:'+title};
    if(Number.isFinite(submittedAt)) row.submittedAt=submittedAt;
    rows.set(key,row);
  }
  const expected = Number(text(tab).match(/\d+/)?.[0]);
  if (incomplete || expected>rows.size || all(root,'a[rel=next],button[aria-label="Next page"]:not([disabled])').length)
    return 'incomplete';
  if (!rows.size && !/no (?:current |active |article )?submissions|no submitted (?:articles|manuscripts)|you (?:have not|haven.t) submitted|暂无投稿/i.test(text(root))) return '';
  return JSON.stringify([...rows.values()].sort((a,b)=>(b.submittedAt||0)-(a.submittedAt||0)));
})()
