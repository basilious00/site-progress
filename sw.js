const V='sp-68a60cd83d',F=["./", "cloud.js", "config.js", "exceljs.min.js", "font.css", "icon-180.png", "icon-192.png", "icon-512.png", "manifest.webmanifest", "plex-arabic-400.woff2", "plex-arabic-500.woff2", "plex-arabic-600.woff2", "plex-arabic-700.woff2", "plex-latin-400.woff2", "plex-latin-500.woff2", "plex-latin-600.woff2", "plex-latin-700.woff2", "three.min.js"];
self.addEventListener('install',e=>e.waitUntil(caches.open(V).then(c=>c.addAll(F.map(f=>new Request(f,{cache:'reload'})))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('sp-')&&x!=V).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
// the newest version when there is a connection, the saved one when there is not
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!='GET'||u.origin!=location.origin)return;const page=e.request.mode=='navigate',k=page?'./':e.request;
 const net=fetch(e.request,{cache:'no-cache'}).then(r=>{if(r.ok){const c=r.clone();caches.open(V).then(q=>q.put(k,c))}return r}),old=()=>caches.match(k,{ignoreSearch:true});
 e.respondWith(/\.(woff2|png)$|three\.min|exceljs/.test(u.pathname)?old().then(r=>r||net):Promise.race([net,new Promise((_,n)=>setTimeout(n,4000))]).catch(()=>old().then(r=>r||net)));net.catch(()=>{})});
