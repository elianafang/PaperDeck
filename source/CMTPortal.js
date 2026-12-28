// Read rendered author data only. No network calls, form submissions, reviewer
// consoles, abstracts, file links, cookies or tokens cross the WebKit boundary.
(() => {
  "use strict";
  const result = (kind, fields) => JSON.stringify({kind, ...fields});
  if (window !== window.top || location.origin !== "https://cmt3.research.microsoft.com" ||
      location.username || location.password) return result("untrusted");
  const visible = e => e && e.getClientRects().length && getComputedStyle(e).visibility !== "hidden";
  const clean = s => (s || "").replace(/\s+/g, " ").trim();
  const text = e => visible(e) ? clean(e.innerText || e.textContent) : "";
  const all = (sel, root=document) => [...root.querySelectorAll(sel)].filter(visible);
  const heading = all('h1,h2,h3,h4,h5,[role=heading],.page-header,.page-title').map(text);
  const slug = path => {
    const m = path.match(/^\/([A-Za-z0-9][\w.-]{0,99})(?:\/(?:Submission(?:\/Index)?|Home(?:\/Index)?))?\/?$/i);
    return m && !/^(?:user|conference|conferences|home|help|docs|admin|api|account|submission)$/i.test(m[1]) ? m[1] : null;
  };
  if (location.pathname === "/User/Login" || visible(document.querySelector("#loginForm"))) return result("login");
  if (document.readyState !== "complete" || all('[aria-busy=true],.loading-overlay,.blockUI.blockOverlay').length)
    return result("wait");
  if (heading.some(s => /^(?:Reviewer|Meta Reviewer|Chair|Area Chair|Senior Meta Reviewer|Program Chair) Console\b/i.test(s)))
    return result("role");
  const tabs = all('a,button,[role=tab]');
  const mine = tabs.find(e => /^My Conferences\b/i.test(text(e)) || /\bmyConferencesClick\b/.test(e.dataset.bind || ""));
  const active = e => e && (e.matches('[aria-selected=true],.active,[aria-current=page],.selected,[aria-pressed=true]') || e.closest('li.active,.nav-item.active'));
  if (mine && heading.some(s => /^Conference List\b/i.test(s))) {
    const other = tabs.find(e => /^All Conferences\b/i.test(text(e)));
    if (active(other) || (!active(mine) && !other?.matches('[aria-selected=false]') && !mine.closest('.btn-primary,.btn-success')))
      return result("selectMine");
    const sites = new Set();
    for (const table of all('table')) {
      if (!all("th,thead td", table).some(c => /^(?:conference )?name$/i.test(text(c))) &&
          !table.querySelector('[data-bind*="conferences" i]')) continue;
      for (const tr of all("tr", table)) {
        for (const link of all('td:first-child a[href]',tr)) {
          let u;
          try {u = new URL(link.href);} catch {continue;}
          const key=slug(u.pathname);
          if (u.origin===location.origin && !u.username && !u.password && key) sites.add(key);
        }
      }
    }
    const count = text(mine).match(/(\d+)/);
    if (count && Number(count[1])===0 && !sites.size) return result("empty");
    if (!sites.size) return result("wait");
    const more = tabs.some(e=>/^show more\b/i.test(text(e)) && !e.disabled) ||
      all('input[type=search],input[placeholder*="search" i]').some(e=>e.value.trim());
    return result("list",{sites:[...sites], partial:more || !!count && Number(count[1])>sites.size});
  }
  if (!heading.some(s => /^Author Console\b/i.test(s))) return result("wait");
  const site=slug(location.pathname);
  if (!site) return result("unsupported");
  const rows=[], ids=new Set();
  const status = value => {
    const s=clean(value).toLowerCase().replace(/[-_]/g," ");
    if (/^(?:desk reject|reject.*desk|administrative reject)/.test(s)) return "deskRejected";
    if (/^(?:withdrawn|withdrawal|withdraw$)/.test(s)) return "withdrawn";
    if (/^(?:reject|not accept|declin|not selected)/.test(s)) return "rejected";
    if (/^(?:accept(?:ed|ance)?|oral|poster|spotlight)\b/.test(s)) return "accepted";
    return "pending";
  };
  // The CMT table has a second, independent header row for search controls.
  for (const table of all("table")) {
    const lines = [...table.rows].filter(visible);
    const header = lines.find(r => [...r.cells].some(c => /^(?:paper |submission |manuscript )?title$/i.test(text(c))));
    if (!header) continue;
    const col = re => [...header.cells].findIndex(c => re.test(text(c)));
    let id = col(/^(?:(?:paper|submission|manuscript)\s*)?(?:id|number|no\.?|#)$/i);
    if (id<0) id=[...header.cells].findIndex(c=>c.matches('[data-bind*="paperIDText"]') || c.querySelector('[data-bind*="paperIDText"]'));
    if (id<0) continue;
    const title=col(/^(?:paper |submission |manuscript )?title$/i);
    const decision=col(/^(?:(?:paper|submission|final|decision)\s+)?(?:status|decision)$/i);
    const authors=col(/^(?:paper )?authors?$/i);
    if (all('thead input,tr:has(th) input,input[placeholder*="filter" i]',table)
        .some(e=>e.value.trim() && !['button','hidden','checkbox'].includes(e.type)))
      return result("partial");
    for (const r of lines) {
      if (r === header || r.closest("thead,tfoot") || r.querySelector("input[placeholder*='filter' i]")) continue;
      const cells=r.cells;
      if (!text(r) || cells.length===1 && /no (?:data|papers|submissions|records|results)/i.test(text(r))) continue;
      const number=text(cells[id]).replace(/^#\s*/,"");
      if (!/^\d{1,12}$/.test(number) || ids.has(number)) return result("partial");
      const cell=cells[title];
      const bound=cell && all('[data-bind*="text: title" i],[data-bind*="text:title" i],strong,b',cell)[0];
      const name=bound ? text(bound) : clean((cell?.innerText || "").split(/\b(?:show|hide) abstract\b/i)[0]);
      if (!name || name.length>2000 || (decision>=0 && !cells[decision])) return result("partial");
      const label=text(cells[decision]);
      const names=authors<0 ? [] : text(cells[authors]).split(/;\s*/).filter(Boolean);
      const complete=names.length>0 && names.every(n=>n.length<=160 && !/[,⋯…@]|\bet al\b|\.\.\./i.test(n));
      ids.add(number);
      rows.push({number,title:name,status:label ? status(label) : null,authors:complete ? names : []});
    }
  }
  if (!rows.length) {
    if (/\bno (?:papers|submissions|records|results|data)(?:\b|$)|\b0\s*-\s*0 of 0\b/i.test(document.body.innerText))
      return result("emptyAuthor",{site});
    return result("wait");
  }
  const range=document.body.innerText.match(/\b(\d+)\s*[-–]\s*(\d+)\s+of\s+(\d+)\b/i);
  if (range && (+range[1]!==1 || +range[2]!==+range[3] || +range[3]!==rows.length)) return result("partial");
  return result("author",{site,rows});
})()
