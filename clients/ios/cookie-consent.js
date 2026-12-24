// Opt-in for this device. Handle cookie banners only, never general terms or forms.
(() => {
 if (window !== top || location.protocol !== 'https:' || location.port || location.username || location.password) return false;
 if (!['openreview.net','ieee.submission.researchexchange.com','auth.submission.researchexchange.com',
       'services10.ieee.org','www.ieee.org','ieee.org','ieee-rex.scienceconnect.io',
       'scienceconnect.io','track.authorhub.elsevier.com'].includes(location.hostname)) return false;
 const flag=Symbol.for('PaperDeck.cookieBanner');
 if (window[flag]) return false;
 const visible=e=>e.getClientRects().length && getComputedStyle(e).visibility==='visible' && !e.closest('[hidden],[inert],[aria-hidden="true"]');
 const panels=document.querySelectorAll('#onetrust-banner-sdk,#CybotCookiebotDialog,#cookie-banner,#cookie-notice,#cookie-consent,.cookie-banner,.cc-window,.osano-cm-dialog,.truste_overlay,[role="dialog"],[role="alertdialog"],[aria-label*="cookie" i],[id*="cookie" i][id*="banner" i]');
 for (const panel of panels) {
   if (!visible(panel) || panel.querySelector('input[type=password],input[autocomplete=one-time-code],input[type=email]')) continue;
   const message=panel.innerText||'';
   if (!/\bcookies?\b/i.test(message) || /terms of (?:use|service)|user agreement|license agreement|服务条款|用户协议|授权协议/i.test(message)) continue;
   for (const el of panel.querySelectorAll('button,[role=button],a.cc-allow,a.cc-dismiss,input[type=button]')) {
     if (!visible(el)||el.disabled||el.form||el.getAttribute('aria-disabled')==='true') continue;
     if (el.tagName==='A' && el.getAttribute('href') && el.getAttribute('href')!=='#') continue;
     const text=(el.innerText||el.value||el.getAttribute('aria-label')||'').trim().replace(/\s+/g,' ');
     if(!/^(?:accept(?: all)?(?: cookies)?|allow all(?: cookies)?|agree and close|agree & proceed|接受(?:所有|全部)?(?:\s*cookies?)?|全部接受|同意所有\s*cookies?)$/i.test(text))continue;
     window[flag]=true;el.click();return true;
   }
 }
 return false;
})()
