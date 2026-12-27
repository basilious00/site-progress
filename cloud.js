// ---- signing in and the shared storage. The server decides what each person may read and record; this file only asks.
window.SPX=(()=>{
const CF=window.SPC||{},ls=(k,v)=>{try{if(v===undefined)return JSON.parse(localStorage.getItem(k));v===null?localStorage.removeItem(k):localStorage.setItem(k,JSON.stringify(v))}catch(e){return null}},E=c=>Object.assign(new Error(c),{code:c});
const $=i=>document.getElementById(i),TX={en:{sign:'Sign in',user:'User name',pass:'Password',in:'Sign in',bad:'The user name or password is not right',slow:'Too many tries. Wait 10 minutes.',net:'No connection. Check the internet and try again.',set:'Set up your site',setP:'This account has full control of the site.',name:'Your name',pass10:'Password, 10 characters or more',pass8:'Password, 8 characters or more',go:'Start',short10:'The password needs 10 characters or more',short8:'The password needs 8 characters or more',nm:'Use 3 to 24 English letters or numbers in the user name, with no spaces',taken:'This user name is already used',need:'Fill in every field',used:'This link was already used. Sign in.',usedJ:'This invitation was already used or replaced. Sign in, or ask your manager for a new one.',hello:n=>`Welcome, ${n}`,joinP:'Your user name is below. Choose a password only you know. You will use both to sign in next time.',load:'Opening the site',lost:'Your access was changed. Sign in again, or ask your manager.',forgot:'Forgot your password? Ask your manager for a new invitation.',other:'العربية',none:'The site could not be opened. Check the internet and try again.',again:'Try again'},
ar:{sign:'تسجيل الدخول',user:'اليوزر نيم',pass:'الباسورد',in:'ادخل',bad:'اليوزر نيم أو الباسورد مش صح',slow:'محاولات كتير. استنى 10 دقايق.',net:'مفيش نت. اتأكد من الاتصال وجرب تاني.',set:'جهز موقعك',setP:'الحساب ده له التحكم الكامل في الموقع.',name:'اسمك',pass10:'باسورد من 10 حروف أو أكتر',pass8:'باسورد من 8 حروف أو أكتر',go:'ابدأ',short10:'الباسورد لازم 10 حروف أو أكتر',short8:'الباسورد لازم 8 حروف أو أكتر',nm:'اليوزر نيم من 3 لـ 24 حرف إنجليزي أو رقم، من غير مسافات',taken:'اليوزر نيم ده مستخدم',need:'املا كل الخانات',used:'اللينك ده اتستخدم قبل كده. سجل دخولك.',usedJ:'الدعوة دي اتستخدمت أو اتغيرت. سجل دخولك، أو اطلب واحدة جديدة من المدير.',hello:n=>`أهلاً ${n}`,joinP:'اليوزر نيم بتاعك تحت. اختار باسورد محدش يعرفه غيرك. هتدخل بيهم المرة الجاية.',load:'بيفتح الموقع',lost:'صلاحيتك اتغيرت. سجل دخولك تاني، أو كلم المدير.',forgot:'نسيت الباسورد؟ اطلب دعوة جديدة من المدير.',other:'English',none:'الموقع ما فتحش. اتأكد من النت وجرب تاني.',again:'جرب تاني'}};
let lang='en';try{lang=/ar/.test(localStorage.getItem('site-progress-lang')||'')?'ar':'en'}catch(e){}
let S=ls('sp-session'),view='in',note='',INV=null,ready,SITE=ls('sp-site'),OWN=ls('sp-owner')||'';const start=new Promise(r=>ready=r);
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
const ns={db:{doc,collection:col,crew:st=>ask('crew',{st}),blocks:(st,b)=>ask('blocks',{st,b}),person:q=>mark(()=>ask('person',q)).then(x=>{next(30);if(x&&x.err)throw E(x.err)}),pass:(old,pass)=>ask('newpass',{old,pass})},
 user:{id:async()=>S?S.id:null,isOwner:async()=>!!(S&&S.o),canEdit:async()=>!!(S&&S.o),can:async()=>true,profiles:async()=>({owner:{name:OWN}})},
 assets:{upload:async b=>{const n=await ask('photo');let r;try{r=await fetch(CF.url+'/storage/v1/object/photos/'+n,{method:'POST',headers:{apikey:CF.key,'content-type':'image/jpeg'},body:b})}catch(e){throw new Error(T().net)}if(!r.ok)throw new Error('');return{id:n}},
  delete:async n=>{await ask('photo_del',{n});await fetch(CF.url+'/storage/v1/object/photos/'+n,{method:'DELETE',headers:{apikey:CF.key}})}},
 downloads:{save:async({filename,data})=>{const f=new File([data],filename,{type:data.type});if(navigator.standalone&&navigator.canShare&&navigator.canShare({files:[f]}))return navigator.share({files:[f]});const a=document.createElement('a');a.href=URL.createObjectURL(f);a.download=filename;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(a.href),60000)}}};
window.claude={use:async n=>{await start;return ns[n]||null}};
// ---- the door
const T=()=>TX[lang];let G=null;
function gate(v,n){view=v;note=n||'';if(!G){G=document.createElement('div');G.id='gate';G.onsubmit=e=>{e.preventDefault();go()};document.body.append(G)}
 const t=T(),f=(id,l,ty,x='')=>`<label><span>${l}</span><input id="${id}" type="${ty}" ${x}></label>`,un=x=>f('gu',t.user,'text',`dir="ltr" autocapitalize="none" autocorrect="off" spellcheck="false" maxlength="24" autocomplete="username" ${x||''}`);G.lang=lang;G.dir=lang=='ar'?'rtl':'ltr';G.className=v=='load'?'ld':'';
 G.innerHTML=`<form novalidate><div class="gi"><svg viewBox="0 0 24 24" width="34" height="34" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 13 18 5l3 5L6 18zM8 10l3 5M13 7.500l3 5M12 15v5"/></svg></div><h1 id="gh"></h1>`+
 (v=='in'?un()+f('gp',t.pass,'password','dir="ltr" maxlength="70" autocomplete="current-password"'):v=='join'?`<p>${t.joinP}</p>`+un('readonly')+f('gp',t.pass8,'password','dir="ltr" maxlength="70" autocomplete="new-password"'):v=='set'?`<p>${t.setP}</p>`+f('gn',t.name,'text','maxlength="40" autocomplete="name"')+un()+f('gp',t.pass10,'password','dir="ltr" maxlength="70" autocomplete="new-password"'):'')+
 (v=='load'?'':`<p class="ge" id="ge" role="alert"></p><button class="gb" id="gb">${v=='in'?t.in:v=='none'?t.again:t.go}</button>`)+(v=='in'?`<p>${t.forgot}</p>`:'')+(v=='load'?'':`<button type="button" class="gl" id="gg">${t.other}</button>`)+'</form>';
 $('gh').textContent=v=='set'?t.set:v=='join'?t.hello(INV.n):v=='load'?t.load:v=='none'?t.none:t.sign;if(v=='join')$('gu').value=INV.u;if($('ge'))$('ge').textContent=note;if($('gg'))$('gg').onclick=()=>{lang=lang=='ar'?'en':'ar';try{localStorage.setItem('site-progress-lang',lang)}catch(e){}gate(view,'')}}
const shutGate=()=>{if(G){G.remove();G=null}};
async function invited(c){gate('load');try{const r=await rpc('invite',{code:c});if(r.err)return gate('in',r.err=='slow'?T().slow:T().usedJ);INV={...r,c};gate('join')}catch(e){gate('in',T().net)}}
let going=false;async function go(){if(going)return;const t=T(),v=view,err=m=>{if($('ge'))$('ge').textContent=m};if(v=='none')return location.reload();if(v=='load')return;
 const p=$('gp').value,u=$('gu').value.trim().toLowerCase(),n=$('gn')?$('gn').value.trim():'';if(!u||!p||v=='set'&&!n)return err(t.need);if(v=='set'&&!/^[a-z0-9][a-z0-9._-]{2,23}$/.test(u))return err(t.nm);if(v=='set'&&p.length<10)return err(t.short10);if(v=='join'&&p.length<8)return err(t.short8);going=true;$('gb').disabled=true;err('');
 try{const r=await(v=='in'?rpc('signin',{uname:u,pass:p}):v=='join'?rpc('join',{code:INV.c,pass:p}):rpc('setup',{key:KEY,name:n,uname:u,pass:p}));
  if(r.err){if(r.err=='bad'&&v!='in'){KEY='';gate('in',v=='set'?t.used:t.usedJ)}else err(r.err=='slow'?t.slow:r.err=='short'?(v=='set'?t.short10:t.short8):r.err=='name'?t.nm:r.err=='taken'?t.taken:t.bad)}
  else{const last=ls('sp-last');if(last&&last!=r.id){X.gone=true;await wipe()}S=r;ls('sp-session',S);ls('sp-last',S.id);SITE=null;ls('sp-site',null);history.replaceState(null,'',location.pathname);if(started||X.gone)return location.reload();await enter()}}
 catch(e){err(e.code=='unavailable'?t.net:t.bad)}going=false;if($('gb'))$('gb').disabled=false}
let started=false,KEY='',gone=false;
async function enter(){gate('load');if(!SITE||!S.o)try{const r=await ask('pull',{st:null,since:0});OWN=r.on||'';ls('sp-owner',OWN);if(r.site){SITE=r.site;ls('sp-site',SITE)}}catch(e){if(e.code=='signed_out')return;if(!SITE)return gate('none')}
 if(!S.o&&!SITE)return gate('none');started=true;ready()}
function lost(){if(gone)return;gone=true;S=null;ls('sp-session',null);clearTimeout(timer);gate('in',T().lost)}
const X={gate,start,site:()=>SITE,sess:()=>S,done:shutGate,fail:()=>gate('none'),pic:n=>CF.url+'/storage/v1/object/public/photos/'+n,link:c=>location.origin+location.pathname.replace(/index\.html$/,'')+(c?'#c='+c:''),
 out:async()=>{const s=S;X.gone=true;S=null;clearTimeout(timer);if(s)try{await rpc('out',{tk:s.t},true)}catch(e){}ls('sp-session',null);ls('sp-last',null);await wipe();location.reload()}};
const h=/^#(c|setup)=([\w-]+)/.exec(location.hash);if(h&&h[1]=='setup')KEY=h[2];
addEventListener('DOMContentLoaded',()=>{if(KEY)gate('set');else if(h&&!(S&&S.o))invited(h[2]);else if(S)enter();else gate('in')});addEventListener('hashchange',()=>{if(/^#(c|setup)=/.test(location.hash))location.reload()});
if('serviceWorker'in navigator&&location.protocol!='file:')addEventListener('load',()=>navigator.serviceWorker.register('sw.js').catch(()=>{}));
return X})();
