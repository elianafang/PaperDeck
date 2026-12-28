'use strict';
(()=>{
const words={
 zh:['访问官网','分享','开源论文投稿看板','投稿进展，','一眼看清。','一键刷新会议和期刊的投稿进展，\n按作者身份筛选，查看评审分数。','观看宣传片','安装引导','打开视频','下载','打开网页版','选择平台','关闭','链接已复制'],
 en:['Website','Share','Open-source submission tracker','Your papers.','One view.','Refresh conference and journal submissions in one click. Filter by author role and check review scores.','Watch video','Install guide','Open video','Download','Open web app','Choose platform','Close','Link copied'],
 ja:['公式サイト','共有','オープンソースの論文投稿管理','論文の進捗を','ひと目で。','学会と学術誌への投稿状況を一括更新。著者の役割で絞り込み、査読スコアを確認できます。','動画を見る','インストール','動画を開く','ダウンロード','Web アプリ','端末を選択','閉じる','コピーしました'],
 ko:['공식 사이트','공유','오픈 소스 논문 투고 관리','논문 투고 현황을','한눈에.','학회와 학술지 투고 현황을 한 번에 새로고침하고 저자 역할별로 심사 점수를 확인하세요.','영상 보기','설치 안내','영상 열기','다운로드','웹 앱 열기','플랫폼 선택','닫기','링크 복사 완료'],
 hi:['वेबसाइट','शेयर','ओपन सोर्स शोधपत्र ट्रैकर','आपके शोधपत्र','एक नज़र में','कॉन्फ़्रेंस और जर्नल में भेजे गए शोधपत्रों की स्थिति अपडेट करें। लेखक की भूमिका के अनुसार छाँटें और समीक्षा अंक देखें।','वीडियो देखें','इंस्टॉल गाइड','वीडियो खोलें','डाउनलोड','वेब ऐप खोलें','प्लैटफ़ॉर्म चुनें','बंद करें','लिंक कॉपी हुआ'],
 de:['Website','Teilen','Open-Source-Tool für Publikationen','Alle Beiträge','im Blick.','Einreichungen bei Konferenzen und Fachzeitschriften aktualisieren, nach Autorenrolle filtern und Bewertungen einsehen.','Video ansehen','Installation','Video öffnen','Download','Web-App öffnen','System wählen','Schließen','Link kopiert'],
 fr:['Site officiel','Partager','Suivi des soumissions en open source','Vos articles','en un coup d’œil.','Actualisez vos soumissions aux conférences et revues. Filtrez par rôle et consultez les notes des évaluateurs.','Voir la vidéo','Installation','Ouvrir la vidéo','Télécharger','Ouvrir l’appli web','Choisir la plateforme','Fermer','Lien copié'],
 ru:['На сайт','Поделиться','Открытый трекер публикаций','Ваши статьи','на одном экране.','Обновляйте статусы заявок на конференции и в журналы, фильтруйте по роли автора и смотрите оценки рецензентов.','Смотреть','Установка','Открыть видео','Скачать','Веб-приложение','Платформа','Закрыть','Ссылка скопирована']
};
const $=s=>document.querySelector(s), all=s=>document.querySelectorAll(s);
const params=new URLSearchParams(location.search);
function language(code){
 const key=String(code||'').toLowerCase().split(/[-_]/)[0];
 return Object.hasOwn(words,key)?key:'';
}
let saved;
try{saved=localStorage.getItem('paperdeck.language')}catch{}
const lang=language(params.get('lang'))||language(saved)||
 (navigator.languages||[navigator.language]).map(language).find(Boolean)||'en';
const t=Object.fromEntries('home share category title accent intro watch guide open get ios platform close copied'.split(' ').map((k,i)=>[k,words[lang][i]]));
document.documentElement.lang=lang==='zh'?'zh-CN':lang;
const progress={"zh": "iOS 与微信小程序开发中", "en": "iOS and WeChat Mini Program in development", "ja": "iOS 版と WeChat ミニプログラムを開発中", "ko": "iOS 앱 및 WeChat 미니 프로그램 개발 중", "fr": "iOS et mini-programme WeChat en développement", "de": "iOS und WeChat Mini Program in Entwicklung", "ru": "iOS и мини-приложение WeChat в разработке", "hi": "iOS और WeChat Mini Program पर काम जारी है"};
$('.availability').textContent=progress[lang];
document.title='PaperDeck · '+t.category;
all('[data-t]').forEach(n=>n.textContent=t[n.dataset.t]);
all('.home').forEach(a=>a.href=lang==='zh'?'/?lang=zh':'/'+lang+'/');
$('#share').ariaLabel=t.share;
$('#art').ariaLabel=t.watch;
$('#choose').ariaLabel=t.platform;
$('#close').ariaLabel=t.close;
const menu=$('#platforms'),toggle=$('#choose'),link=$('#get');
const urls={windows:packages.windows.url,mac:'/releases/PaperDeck-'+(release.artifact||release.version)+'-mac.zip',android:packages.android.url};
for(const key in urls)urls[key]=new URL(urls[key],'https://paperdeck.pilab.work/').href;
const detected=detectPlatform(navigator);
const os=urls[detected]?detected:'';
const names={mac:'macOS',windows:'Windows',android:'Android'};
menu.querySelectorAll('a').forEach(a=>a.href=urls[a.dataset.os]);
function expand(open){
 menu.hidden=!open;
 toggle.setAttribute('aria-expanded',String(open));
 if(open)menu.querySelector('a').focus({preventScroll:true});
}
if(os){
 link.href=urls[os];
 link.setAttribute('download','');
 $('#get span').textContent=t.get+' '+names[os];
}else{
 $('#get span').textContent=t.platform;
 link.onclick=e=>{e.preventDefault();expand(menu.hidden)};
}
$('.guide').href='/'+lang+'/'+(os?'?platform='+os:'')+'#install';
toggle.onclick=()=>expand(menu.hidden);
menu.onclick=()=>expand(false);
document.addEventListener('click',e=>{if(!e.target.closest('.split'))expand(false)});
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!menu.hidden){expand(false);toggle.focus()}});
const dialog=$('#cinema'),film=$('video');
const suffix=lang==='zh'?'':'-en';
film.lang=lang==='zh'?'zh-CN':'en';
const filmRevision=suffix?'a7150938f3bf' : '01b13329ec95';
film.poster='/poster/cover'+suffix+'.jpg?v='+filmRevision;
film.src='https://paperdeck.pilab.work/poster/paperdeck'+suffix+'.mp4?v='+filmRevision;
$('#fallback').href=film.src;
all('.watch').forEach(button=>button.onclick=()=>{
 dialog.showModal();
 film.play().catch(()=>{if(film.error)$('#fallback').hidden=false});
});
film.onerror=()=>$('#fallback').hidden=false;
$('#close').onclick=()=>dialog.close();
dialog.onclick=e=>{if(e.target===dialog)dialog.close()};
dialog.onclose=()=>film.pause();
$('#share').onclick=async()=>{
 const url=new URL('/poster/',location.href);
 url.searchParams.set('lang',lang);
 try{
   if(navigator.share)return await navigator.share({title:document.title,url:url.href});
   await navigator.clipboard.writeText(url.href);
   $('#notice').textContent=t.copied;setTimeout(()=>$('#notice').textContent='',2000);
 }catch(e){if(e.name!=='AbortError')window.prompt(t.share,url.href)}
};
const sky=$('#ribbon'),svgNS='http://www.w3.org/2000/svg';
for(let i=0;i<51;i++){
 const r=i/50,line=document.createElementNS(svgNS,'path');
 line.setAttribute('d','M -80 '+(630+260*r)+' C 345 '+(215+620*r)+' 970 '+(1220-680*r)+' 1490 '+(130+430*r));
 line.setAttribute('stroke','#ff76ac');line.setAttribute('stroke-width',i===50?'1.8':'0.95');
 line.setAttribute('opacity',.04+.18*r*r);sky.append(line);
}
for(let i=0;i<100;i++){
 const star=document.createElementNS(svgNS,'circle');
 star.setAttribute('cx',i*327.56%1400);star.setAttribute('cy',i*i*17.23%800);star.setAttribute('r',.6+i%3*.3);star.setAttribute('fill','#fff4fb');star.setAttribute('stroke','none');star.setAttribute('opacity',.12+(i%7)*.033);sky.append(star);
}
function detectPlatform(device){
  const hints=String(device.userAgentData?.platform||'').toLowerCase();
  const ua=device.userAgent||'', platform=device.platform||'';
  if(hints==='android'||/Android/i.test(ua))return 'android';
  if(hints==='ios'||/iPhone|iPad|iPod/i.test(ua+' '+platform))return 'ios';
  if(hints==='windows'||/Windows NT|Win64|Win32|WinARM/i.test(ua+' '+platform))return 'windows';
  if(hints==='macos'||/Macintosh|MacIntel|MacPPC|Mac OS X/i.test(ua+' '+platform)){
    return device.maxTouchPoints>1?'ios':'mac';
  }
  return '';
}
})();
