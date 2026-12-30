(() => {
 const provider='__PROVIDER__';
 if(window!==window.top||location.protocol!=='https:'||location.username||location.password||location.port)return 'manual';
 const host=location.hostname,path=location.pathname;
 if((provider==='Wiley'||provider==='Taylor & Francis') && (host==='orcid.org'||path.includes('/orcid/')))return 'manual';
 const state=(()=>{/*CLASSIFY*/})();
 if(state==='limit'||/^429\b/.test(document.body?.innerText||''))return 'limit';
 if(['denied','verify','blocked'].includes(state))return state==='denied'?'denied':'verify';
 if(provider==='ScholarOne'){
   if(host!=='mc.manuscriptcentral.com'||!/^\/[a-z0-9][a-z0-9_-]{0,63}\/?$/i.test(path))return 'manual';
   if([...document.querySelectorAll('input[type=password],input[autocomplete=one-time-code]')].some(n=>n.getClientRects().length))return 'manual';
   return 'read';
 }
 if(provider==='BMJ'){
   if(host!=='whereismypaper.bmj.com')return 'manual';
   if(document.querySelector('.loginrequiredTitle,#notfound-section'))return 'manual';
   if(/^\/manuscript-details(?:\/[a-z0-9][a-z0-9._-]{1,79})?\/?$/i.test(path))return 'read';
   return 'manual';
 }
 if(provider==='Frontiers'){
   if(host!=='www.frontiersin.org')return 'manual';
   if(/^\/my-frontiers(?:\/(?:overview|(?:my-)?submissions))?\/?$/.test(path))return 'read';
   if(path!=='/people/login'||location.hash)return 'manual';
 }
 if(provider==='Taylor & Francis' || provider==='Wiley'){
   const home=provider==='Wiley'?'authors.wiley.com':'rp.tandfonline.com';
   if(host===home && /^\/dashboard\/?$/.test(path))return 'read';
   if (host!==home && !(provider==='Wiley' ? host==='wiley.scienceconnect.io' && path==='/login' : host==='accounts.taylorfrancis.com' && /^\/identity\/?$/.test(path)))
     return state==='form'?'manual':'wait';
 }
 if(provider==='Springer Nature' && ['link.springernature.com','my-profile.springernature.com'].includes(host))return 'read';
 const publisher=provider==='Taylor & Francis'||provider==='Wiley';
 const login=provider==='Frontiers' ? path==='/people/login' : publisher ? host==='accounts.taylorfrancis.com'||host==='wiley.scienceconnect.io' : provider==='Springer Nature' ? host==='idp.springernature.com' :
             provider==='CMT' ? host==='cmt3.research.microsoft.com' && path==='/User/Login' && !location.hash :
             provider==='OpenReview' ? host==='openreview.net' && path==='/login' :
             provider==='IEEE' && host==='services10.ieee.org' && path==='/idp/SSO.saml2';
 if(login&&(publisher||state==='form'||provider==='Springer Nature')){
   return (()=>{/*VALIDATE*/
     return identify ? 'identify' : 'credentials';
   })();
 }
 if(provider==='OpenReview'&&host==='openreview.net'){
   const nav=document.querySelector('nav');
   if(nav?.querySelector('a[href^="/login"]')&&path==='/')return 'login';
   if(path!=='/'&&nav?.querySelector('a[href="/activity"]')&&nav.querySelector('a[href="/tasks"]'))return 'home';
   if(path==='/'&&[...document.querySelectorAll('a[href*="/group"]')].some(a=>{
     try {return new URL(a.href).searchParams.get('id')?.endsWith('/Authors');}catch{return false;}
   }))return 'read';
 }
 if(provider==='CMT' && host==='cmt3.research.microsoft.com' && path!=='/User/Login')return 'read';
 if(provider==='IEEE'){
   if(host==='publishingportal.ieee.org' && /^\/app\/dashboard\/?$/.test(path))return 'read';
   if(host==='ieee.submission.researchexchange.com'&&path.startsWith('/submission/dashboard'))return 'read';
   if(['ieee.org','www.ieee.org'].includes(host)&&path==='/profile/public/createwebaccount/showCreateAccount.html'){
     const link=[...document.querySelectorAll('a')].find(a=>/^sign in(?:\s|$)/i.test(a.innerText.trim())&&a.getClientRects().length);
     if(link&&!window.__pdOpenedLogin){window.__pdOpenedLogin=true;link.click();}
   }
 }
 return 'wait';
})()
