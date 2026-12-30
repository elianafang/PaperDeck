// Runs only in the active official portal. Wait for the submission list on
// client-side navigations as well as full loads. Never fill a sign-in form.
(() => {
  if (window !== window.top || location.protocol !== 'https:' || location.port ||
      location.username || location.password) return 'stop';
  const host = location.hostname;
  const text = (document.body?.innerText || '').slice(0, 1400);
  if (/^\s*(?:429\b|too many requests|rate limit exceeded|访问次数过多|请求过于频繁)/im.test(text)) {
    return 'limit';
  }
  if (document.hidden || document.querySelector('input[type=password],input[autocomplete="one-time-code"]') ||
      /verification code|verify you are human|security verification|验证码/i.test(text)) return 'wait';
  if (host === 'openreview.net') {
    const authorPage = href => {
      try {
        const u = new URL(href);
        return u.origin === location.origin && u.pathname === '/group' && u.searchParams.get('id')?.endsWith('/Authors');
      } catch { return false; }
    };
    const authors = [...document.querySelectorAll('a[href]')].filter(a => authorPage(a.href));
    if (!authorPage(location.href) && !authors.length) return 'wait';
    if (!document.cookie.split(';').some(c => c.trim().startsWith('openreview.user='))) return 'wait';
    // Avoid importing only the first group while the homepage is hydrating.
    const slot = Symbol.for('PaperDeck.ready.__RUN_ID__');
    const signature = JSON.stringify([location.href, ...authors.map(a => a.href)]);
    if (window[slot] !== signature) { window[slot] = signature; return 'wait'; }
  } else if (host === 'ieee.submission.researchexchange.com') {
    if (!/^\/submission\/dashboard\/?$/.test(location.pathname) ||
      ![...document.querySelectorAll('h1,h2,h3,[role=heading]')].some(n => /^My Submissions$/i.test(n.innerText.trim()))) return 'wait';
  } else if (['link.springernature.com','my-profile.springernature.com'].includes(host)) {
    // The reader also follows the official sign-in link on a signed-out home page.
    if (!text.trim()) return 'wait';
  } else if (host === 'whereismypaper.bmj.com') {
    if (!/^\/manuscript-details(?:\/[a-z0-9][a-z0-9._-]{1,79})?\/?$/i.test(location.pathname))return 'stop';
    if (!document.querySelector('.articleListItems .cards,.manuscriptDetailsContainer,#msId,#msTitle'))return 'wait';
  } else if (host === 'www.frontiersin.org') {
    if (!/^\/my-frontiers(?:\/(?:overview|(?:my-)?submissions))?\/?$/.test(location.pathname) || !text.trim()) return 'wait';
  } else if (['authors.wiley.com','rp.tandfonline.com'].includes(host)) {
    if (!/^\/dashboard\/?$/.test(location.pathname) || !text.trim()) return 'wait';
  } else if (host === 'webapps.elsevier.cn' && location.pathname === '/st-wechat/manuscript-status') {
    if (!document.querySelector('[data-cy="details-manuscript-status"]')) return 'wait';
  } else return 'stop';
  return 'ready';
})()
