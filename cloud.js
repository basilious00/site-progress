// ---- signing in and the shared storage. The server decides what each person may read and record; this file only asks.
window.SPX=(()=>{
const CF=window.SPC||{},ls=(k,v)=>{try{if(v===undefined)return JSON.parse(localStorage.getItem(k));v===null?localStorage.removeItem(k):localStorage.setItem(k,JSON.stringify(v))}catch(e){return null}},E=c=>Object.assign(new Error(c),{code:c});
const $=i=>document.getElementById(i),TX={en:{t:'Site progress',code:'Enter your code',codeP:'The site manager sent you an 8-character code.',open:'Open',mgr:'I am the site manager',man:'Site manager',pass:'Password',in:'Sign in',back:'I have a code',bad:'This code is not right',badP:'This password is not right',slow:'Too many tries. Wait 10 minutes.',net:'No connection. Check the internet and try again.',set:'Set up your site',setP:'Choose the password only you will use. It opens the full control of the site.',name:'Your name',pass2:'Password, 10 characters or more',go:'Start',short:'Write your name and a password of 10 characters or more',used:'This setup link was already used. Sign in as the site manager.',load:'Opening the site',lost:'Your code was changed or removed. Ask the site manager for a new one.',lostO:'Sign in again',other:'العربية',none:'The site could not be opened. Check the internet and try again.',again:'Try again'},
ar:{t:'متابعة الموقع',code:'اكتب الكود بتاعك',codeP:'مدير الموقع بعتلك كود من 8 حروف وأرقام.',open:'افتح',mgr:'أنا مدير الموقع',man:'مدير الموقع',pass:'الباسورد',in:'ادخل',back:'معايا كود',bad:'الكود ده مش صح',badP:'الباسورد ده مش صح',slow:'محاولات كتير. استنى 10 دقايق.',net:'مفيش نت. اتأكد من الاتصال وجرب تاني.',set:'جهز موقعك',setP:'اختار باسورد ليك انت بس. بيفتح لك التحكم الكامل في الموقع.',name:'اسمك',pass2:'باسورد من 10 حروف أو أكتر',go:'ابدأ',short:'اكتب اسمك وباسورد من 10 حروف أو أكتر',used:'لينك التجهيز ده اتستخدم قبل كده. ادخل كمدير الموقع.',load:'بيفتح الموقع',lost:'الكود بتاعك اتغير أو اتمسح. اطلب واحد جديد من مدير الموقع.',lostO:'ادخل تاني',other:'English',none:'الموقع ما فتحش. اتأكد من النت وجرب تاني.',again:'جرب تاني'}};
let lang='en';try{lang=/ar/.test(localStorage.getItem('site-progress-lang')||'')?'ar':'en'}catch(e){}
let S=ls('sp-session'),view='code',note='',ready,SITE=ls('sp-site'),OWN=ls('sp-owner')||'';const start=new Promise(r=>ready=r);
// ---- one call to the server
async function rpc(f,a={},keep){const c=new AbortController,t=setTimeout(()=>c.abort(),25000);let r;try{r=await fetch(CF.url+'/rest/v1/rpc/sp_'+f,{method:'POST',headers:{apikey:CF.key,'content-type':'application/json'},body:JSON.stringify(a),signal:c.signal,keepalive:!!keep});const x=await r.text();if(r.ok)return x?JSON.parse(x):null}catch(e){throw E('unavailable')}finally{clearTimeout(t)}
 if(r.status==401&&a.tk){if(S&&a.tk==S.t)lost();throw E('signed_out')}throw E(r.status==429?'resource_exhausted':r.status>=500||r.status==404?'unavailable':'invalid_argument')}
const ask=(f,a)=>S?rpc(f,{tk:S.t,...a}):Promise.reject(E('signed_out'));
// ---- a copy on the phone, so the site opens without a connection
const idb=new Promise(ok=>{try{const q=indexedDB.open('site-progress',1);q.onupgradeneeded=()=>q.result.createObjectStore('kv');q.onsuccess=()=>ok(q.result);q.onerror=q.onblocked=()=>ok(null)}catch(e){ok(null)}});
const kv=async(k,v)=>{const d=await idb;if(!d)return null;return new Promise(ok=>{try{const s=d.transaction('kv',v===undefined?'readonly':'readwrite').objectStore('kv'),q=v===undefined?s.get(k):v===null?s.clear():s.put(v,k);q.onsuccess=()=>ok(q.result);q.onerror=()=>ok(null)}catch(e){ok(null)}})};
async function wipe(){try{for(const k of Object.keys(localStorage))if(k.startsWith('site-progress-')&&!/-(lang|dev|theme)$/.test(k)||k=='sp-site')localStorage.removeItem(k)}catch(e){}SITE=null;await kv('*',null)}
// ---- watching one site
const J=x=>JSON.parse(JSON.stringify(x)),snap=(id,d,c)=>({id,exists:d!=null,data:()=>d==null?undefined:J(d),metadata:{fromCache:!!c,hasPendingWrites:false}});
let W=null,siteSubs=new Set,puts=0,timer=0,busy=false,touched=Date.now(),saver=0;
const open=st=>{if(W&&W.st==st)return W;const w=W={st,rev:0,docs:{},cells:{},crew:null,live:false,subs:new Set,cached:null};w.cached=kv('w:'+st).then(q=>{if(q&&W==w&&!w.live){Object.assign(w,{rev:q.rev,docs:q.docs,cells:q.cells,crew:q.crew});w.has=true;w.subs.forEach(s=>s.all())}});return w};
const keepCopy=()=>{clearTimeout(saver);const w=W;saver=setTimeout(()=>{if(w)kv('w:'+w.st,{rev:w.rev,docs:w.docs,cells:w.cells,crew:w.crew})},1200)};
const next=ms=>{clearTimeout(timer);timer=setTimeout(pull,ms)};
async function pull(){clearTimeout(timer);if(!S||document.hidden)return;if(busy)return next(400);busy=true;const w=W,p0=puts;let wait=Date.now()-touched>120000?15000:5000;
 try{if(w)await w.cached;const r=await ask('pull',{st:w?w.st:null,since:w?w.rev:0});OWN=r.on||'';ls('sp-owner',OWN);
  if(r.site&&(!SITE||SITE.at!=r.site.at||SITE.id!=r.site.id)){SITE=r.site;ls('sp-site',SITE);siteSubs.forEach(f=>f(snap('site',SITE)))}
  if(w&&w==W&&r.rev!=null){if(p0!=puts)wait=50;else{const first=!w.live;w.live=true;w.rev=r.rev;for(const[p,d]of r.docs)d==null?delete w.docs[p]:w.docs[p]=d;Object.assign(w.cells,r.cells);if(r.crew)w.crew=r.crew;const n={docs:new Set(r.docs.map(q=>q[0])),cells:r.cells,crew:!!r.crew};w.subs.forEach(s=>first?s.all():s.some(n));if(first||n.docs.size||n.crew||Object.keys(r.cells).length)keepCopy()}}
  else if(w!=W)wait=50}
 catch(e){wait=e.code=='signed_out'?0:8000}busy=false;if(wait)next(wait)}
document.addEventListener('visibilitychange',()=>{if(!document.hidden)next(50)});addEventListener('online',()=>next(50));addEventListener('pointerdown',()=>{if(Date.now()-touched>120000)next(200);touched=Date.now()},true);
const later=f=>setTimeout(f,0);
function watch(p,f){const m=/^(?:sites|crew)\/([^/]+)|^setup\/(.+)_(?:names|counts)$/.exec(p);if(p=='app/site'){siteSubs.add(f);if(SITE)later(()=>f(snap('site',SITE,true)));return()=>siteSubs.delete(f)}
 if(!m)return()=>{};const w=open(m[1]||m[2]),c=()=>!w.live;let s;
 if(/\/tables$/.test(p)){const g=(t,k)=>{const d=[{id:'all',exists:true,data:()=>({t:J(t)}),metadata:{fromCache:k}}];f({docs:d,docChanges:()=>d.map(doc=>({type:'modified',doc})),metadata:{fromCache:k}})};s={all:()=>g(w.cells,c()),some:n=>{if(Object.keys(n.cells).length)g(n.cells,false)}}}
 else if(/\/notes$/.test(p)){const g=()=>f({docs:Object.keys(w.docs).filter(k=>k.startsWith(p+'/')).map(k=>snap(k.slice(p.length+1),w.docs[k])),metadata:{fromCache:c()}});s={all:g,some:n=>{if([...n.docs].some(k=>k.startsWith(p+'/')))g()}}}
 else if(p.startsWith('crew/')){const g=()=>f(snap(w.st,w.crew?{m:w.crew,salt:'-'}:null,c()));s={all:g,some:n=>{if(n.crew)g()}}}
 else{const g=()=>f(snap(p.split('/').pop(),w.docs[p]??null,c()));s={all:g,some:n=>{if(n.docs.has(p))g()}}}
 w.subs.add(s);if(w.live||w.has)later(()=>{if(w.subs.has(s))s.all()});next(20);return()=>w.subs.delete(s)}
const mark=async f=>{puts++;try{return await f()}finally{puts++}};
const doc=p=>({id:p.split('/').pop(),path:p,
 get:async()=>{const k=p.startsWith('layouts/');if(k){const c=await kv(p);if(c)return snap(p.split('/').pop(),c,true)}const d=await ask('get',{p});if(k&&d)kv(p,d);return snap(p.split('/').pop(),d)},
 set:d=>mark(()=>ask('set',{p,d})).then(()=>next(30)),
 update:async d=>{const m=/^sites\/([^/]+)\/tables\//.exec(p);if(!m)return mark(()=>ask('set',{p,d,patch:true})).then(()=>next(30));const t={};for(const i in d.t)t[i]={d:d.t[i].d,u:d.t[i].u};
  const r=await mark(()=>ask('cells',{st:m[1],t}));if(r.no&&r.no.length)setTimeout(()=>X.refused&&X.refused(r.no),80);const w=W;if(w&&w.st==m[1])for(const i in t)if(!r.no.includes(+i))w.cells[i]={...t[i],at:Date.now(),by:S.id};keepCopy()},
 delete:()=>mark(()=>ask('del',{p})).then(()=>next(30)),onSnapshot:f=>watch(p,f)});
const col=(p,q={})=>({doc:i=>doc(p+'/'+i),add:async d=>{const r=doc(p+'/'+Date.now().toString(36)+Math.random().toString(36).slice(2,8));await r.set(d);return r},
 where:(f,o,v)=>col(p,{...q,d1:v,...(o=='=='?{d2:v}:{})}),orderBy:()=>col(p,q),limit:()=>col(p,q),get:async()=>{const l=await ask('list',{c:p,...q}),d=l.map(x=>snap(x[0],x[1]));return{docs:d,size:d.length}},onSnapshot:f=>watch(p,f)});
const ns={db:{doc,collection:col,codes:st=>ask('codes',{st}),blocks:(st,b)=>ask('blocks',{st,b}),person:(st,pid,name,blocks,code,active)=>mark(()=>ask('person',{st,pid,name,blocks,code,active})).then(()=>next(30))},
 user:{id:async()=>S?S.id:null,isOwner:async()=>!!(S&&S.o),canEdit:async()=>!!(S&&S.o),can:async()=>true,profiles:async()=>({owner:{name:OWN}})},
 assets:{upload:async b=>{const n=await ask('photo');let r;try{r=await fetch(CF.url+'/storage/v1/object/photos/'+n,{method:'POST',headers:{apikey:CF.key,'content-type':'image/jpeg'},body:b})}catch(e){throw new Error(T().net)}if(!r.ok)throw new Error('');return{id:n}},
  delete:async n=>{await ask('photo_del',{n});await fetch(CF.url+'/storage/v1/object/photos/'+n,{method:'DELETE',headers:{apikey:CF.key}})}},
 downloads:{save:async({filename,data})=>{const f=new File([data],filename,{type:data.type});if(navigator.standalone&&navigator.canShare&&navigator.canShare({files:[f]}))return navigator.share({files:[f]});const a=document.createElement('a');a.href=URL.createObjectURL(f);a.download=filename;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(a.href),60000)}}};
window.claude={use:async n=>{await start;return ns[n]||null}};
// ---- the door
const T=()=>TX[lang];let G=null;
function gate(v,n){view=v;note=n||'';if(!G){G=document.createElement('div');G.id='gate';G.onsubmit=e=>{e.preventDefault();go()};document.body.append(G)}
 const t=T(),f=(id,l,ty,x='')=>`<label><span>${l}</span><input id="${id}" type="${ty}" ${x}></label>`;G.lang=lang;G.dir=lang=='ar'?'rtl':'ltr';G.className=v=='load'?'ld':'';
 G.innerHTML=`<form novalidate><div class="gi"><svg viewBox="0 0 24 24" width="34" height="34" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 13 18 5l3 5L6 18zM8 10l3 5M13 7.500l3 5M12 15v5"/></svg></div><h1>${v=='set'?t.set:v=='own'?t.man:v=='load'?t.load:v=='none'?t.none:t.code}</h1>`+
 (v=='code'?`<p>${t.codeP}</p><input id="gc" class="gc" dir="ltr" autocomplete="off" autocapitalize="characters" spellcheck="false" maxlength="9" aria-label="${t.code}" placeholder="····-····">`:v=='own'?f('gp',t.pass,'password','autocomplete="current-password"'):v=='set'?`<p>${t.setP}</p>`+f('gn',t.name,'text','maxlength="40" autocomplete="name"')+f('gp',t.pass2,'password','autocomplete="new-password" maxlength="70"'):'')+
 (v=='load'?'':`<p class="ge" id="ge" role="alert"></p><button class="gb" id="gb">${v=='set'?t.go:v=='own'?t.in:v=='none'?t.again:t.open}</button>`)+(v=='code'||v=='own'?`<button type="button" class="gl" id="gs">${v=='code'?t.mgr:t.back}</button>`:'')+(v=='load'?'':`<button type="button" class="gl" id="gg">${t.other}</button>`)+'</form>';
 if($('ge'))$('ge').textContent=note;if($('gs'))$('gs').onclick=()=>gate(v=='code'?'own':'code');if($('gg'))$('gg').onclick=()=>{lang=lang=='ar'?'en':'ar';try{localStorage.setItem('site-progress-lang',lang)}catch(e){}gate(view,'')};
 const i=G.querySelector('input');if(i&&v!='code')i.focus();if($('gc'))$('gc').oninput=e=>{const c=clean(e.target.value);e.target.value=c.length>4?c.slice(0,4)+'-'+c.slice(4):c;if(c.length==8)go()}}
const clean=s=>s.replace(/[٠-٩]/g,d=>'٠١٢٣٤٥٦٧٨٩'.indexOf(d)).toUpperCase().replace(/[^A-Z0-9]/g,'').slice(0,8),shutGate=()=>{if(G){G.remove();G=null}};
let going=false;async function go(c0){if(going)return;const t=T(),err=m=>{if($('ge'))$('ge').textContent=m};if(view=='none')return location.reload();const v=c0?'code':view,c=c0||($('gc')?clean($('gc').value):'');if(v=='code'&&c.length!=8)return err(t.bad);
 const p=$('gp')?$('gp').value:'',n=$('gn')?$('gn').value.trim():'';if(v=='set'&&(!n||p.length<10))return err(t.short);if(v=='own'&&!p)return;going=true;if($('gb'))$('gb').disabled=true;err('');
 try{const r=await(v=='code'?rpc('login',{code:c}):v=='own'?rpc('owner',{pass:p}):rpc('setup',{key:KEY,name:n,pass:p}));if(r.err){if(v=='set'&&r.err=='bad'){KEY='';gate('own',t.used)}else if(c0)gate('code',r.err=='slow'?t.slow:t.bad);else{err(r.err=='slow'?t.slow:r.err=='short'?t.short:v=='own'?t.badP:t.bad);if($('gc'))$('gc').value=''}}
  else{const last=ls('sp-last');if(last&&last!=r.id){X.gone=true;await wipe()}S=r;ls('sp-session',S);ls('sp-last',S.id);SITE=null;ls('sp-site',null);history.replaceState(null,'',location.pathname);if(started)return location.reload();await enter()}}
 catch(e){if(c0)gate('code',t.net);else err(e.code=='unavailable'?t.net:t.bad)}going=false;if($('gb'))$('gb').disabled=false}
let started=false,KEY='',gone=false;
async function enter(){gate('load');if(!SITE||!S.o)try{const r=await ask('pull',{st:null,since:0});OWN=r.on||'';ls('sp-owner',OWN);if(r.site){SITE=r.site;ls('sp-site',SITE)}}catch(e){if(e.code=='signed_out')return;if(!SITE)return gate('none')}
 if(!S.o&&!SITE)return gate('none');started=true;ready()}
function lost(){if(gone)return;gone=true;const o=S&&S.o;S=null;ls('sp-session',null);clearTimeout(timer);gate(o?'own':'code',o?T().lostO:T().lost)}
const X={gate,start,site:()=>SITE,sess:()=>S,done:shutGate,fail:()=>gate('none'),pic:n=>CF.url+'/storage/v1/object/public/photos/'+n,link:c=>location.origin+location.pathname.replace(/index\.html$/,'')+(c?'#c='+c:''),
 out:async()=>{const s=S;X.gone=true;S=null;clearTimeout(timer);if(s)try{await rpc('out',{tk:s.t},true)}catch(e){}ls('sp-session',null);ls('sp-last',null);await wipe();location.reload()}};
const h=/^#(c|setup)=([\w-]+)/.exec(location.hash);if(h&&h[1]=='setup')KEY=h[2];
addEventListener('DOMContentLoaded',()=>{if(KEY)gate('set');else if(h&&!(S&&S.o)){gate('load');go(clean(h[2]))}else if(S)enter();else gate('code')});addEventListener('hashchange',()=>{if(/^#(c|setup)=/.test(location.hash))location.reload()});
if('serviceWorker'in navigator&&location.protocol!='file:')addEventListener('load',()=>navigator.serviceWorker.register('sw.js').catch(()=>{}));
return X})();
