const version='paperdeck-app-v11-domain';
const files=['./','./index.html','./app.webmanifest','./deck.css','./model.js','./deck.js','./icon.png','./large.png','./touch.png'];
const allowed=new Set(files.map(f=>new URL(f,self.location.href).href));
self.addEventListener('install',event=>event.waitUntil(caches.open(version).then(c=>c.addAll(files))));
self.addEventListener('message',event=>{
  if(event.data==='APPLY_UPDATE')event.waitUntil(self.skipWaiting());
});
self.addEventListener('activate',event=>event.waitUntil((async()=>{
  for(const key of await caches.keys()) if(key.startsWith('paperdeck-app-') && key!==version) await caches.delete(key);
  await self.clients.claim();
})()));
self.addEventListener('fetch',event=>{
  if(event.request.method==='GET' && allowed.has(event.request.url))
    event.respondWith(caches.open(version).then(async c=>(await c.match(event.request))||fetch(event.request)));
});
