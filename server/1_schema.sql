-- Site progress: all data sits in a schema the web cannot reach. The only doors are the sp_ functions,
-- and every one of them checks who is asking before it reads or writes.
create schema if not exists app;
create sequence app.rev;
create table app.cfg(k text primary key, v text not null);
create table app.people(id text primary key, site text not null, name text not null, code text unique, blocks jsonb not null default '[]', active boolean not null default true, rev bigint not null);
create index on app.people(site);
create table app.sessions(h text primary key, who text not null, made timestamptz not null default now(), seen timestamptz not null default now());
create index on app.sessions(who);
create table app.docs(path text primary key, coll text not null, data jsonb, by text not null, rev bigint not null, at timestamptz not null default now());
create index on app.docs(coll, rev);
create table app.cells(site text not null, i int not null, d jsonb not null, u jsonb not null, by text not null, at bigint not null, rev bigint not null, primary key(site, i));
create index on app.cells(site, rev);
create table app.site_blocks(site text primary key, b int[] not null);
create table app.fails(ip text not null, at timestamptz not null default now());
create index on app.fails(ip, at);
create table app.photos(name text primary key, site text not null, by text not null, made timestamptz not null default now(), del boolean not null default false);
do $$declare t text;begin foreach t in array array['cfg','people','sessions','docs','cells','site_blocks','fails','photos'] loop execute format('alter table app.%I enable row level security',t);end loop;end$$;
revoke all on schema app from public;
revoke all on all tables in schema app from public;

create function app.sha(t text) returns text language sql immutable set search_path='' as $$select encode(sha256(convert_to(t,'UTF8')),'hex')$$;
create function app.deny() returns void language plpgsql set search_path='' as $$begin raise sqlstate 'PT403' using message='not_allowed';end$$;
create function app.ip() returns text language sql stable set search_path='' as $$select coalesce(h->>'cf-connecting-ip',split_part(h->>'x-forwarded-for',',',1),'?') from (select nullif(current_setting('request.headers',true),'')::json h) q$$;
-- 'owner' or 'c:<person>'
create function app.who(tk text) returns text language plpgsql set search_path='' as $$declare w text;s timestamptz;begin
 select who,seen into w,s from app.sessions where h=app.sha(tk);
 if w is null then raise sqlstate 'PT401' using message='signed_out';end if;
 if s<now()-interval '1 hour' then update app.sessions set seen=now() where h=app.sha(tk);end if;return w;end$$;
create function app.site_of(w text) returns text language sql stable set search_path='' as $$select site from app.people where id=substr(w,3) and active$$;
create function app.may(w text, st text, n int) returns boolean language sql stable set search_path='' as $$
 select w='owner' or exists(select 1 from app.people p join app.site_blocks s on s.site=p.site where p.id=substr(w,3) and p.active and p.site=st and n>=0 and s.b[n+1] is not null and (p.blocks='"all"'::jsonb or p.blocks @> to_jsonb(s.b[n+1])))$$;
create function app.slow() returns boolean language sql stable set search_path='' as $$select count(*)>=12 from app.fails where ip=app.ip() and at>now()-interval '10 minutes'$$;
create function app.session(w text) returns json language plpgsql set search_path='' as $$declare t text:=encode(extensions.gen_random_bytes(24),'hex');begin
 insert into app.sessions(h,who) values(app.sha(t),w);delete from app.sessions where seen<now()-interval '120 days';
 return json_build_object('t',t,'id',w,'o',w='owner','n',case when w='owner' then (select v from app.cfg where k='owner_name') else (select name from app.people where id=substr(w,3)) end,'s',app.site_of(w));end$$;
-- one writer at a time, so nobody polling can miss a change
create function app.next() returns bigint language plpgsql set search_path='' as $$begin perform pg_advisory_xact_lock(7710);return nextval('app.rev');end$$;

create function public.sp_setup(key text, name text, pass text) returns json language plpgsql security definer set search_path='' as $$begin
 if app.slow() then return json_build_object('err','slow');end if;
 if not exists(select 1 from app.cfg where k='setup' and v=app.sha(sp_setup.key)) then insert into app.fails(ip) values(app.ip());return json_build_object('err','bad');end if;
 if length(pass)<10 or length(pass)>70 or length(trim(name))<1 or length(name)>40 then return json_build_object('err','short');end if;
 delete from app.cfg where k in('setup','owner','owner_name');delete from app.sessions where who='owner';
 insert into app.cfg values('owner',extensions.crypt(pass,extensions.gen_salt('bf',10))),('owner_name',trim(name));return app.session('owner');end$$;
create function public.sp_owner(pass text) returns json language plpgsql security definer set search_path='' as $$declare h text;begin
 if app.slow() then return json_build_object('err','slow');end if;select v into h from app.cfg where k='owner';
 if h is null or length(pass)>70 or extensions.crypt(pass,h)<>h then insert into app.fails(ip) values(app.ip());return json_build_object('err','bad');end if;return app.session('owner');end$$;
create function public.sp_login(code text) returns json language plpgsql security definer set search_path='' as $$declare p text;c text:=upper(regexp_replace(sp_login.code,'[^A-Za-z0-9]','','g'));begin
 if app.slow() then return json_build_object('err','slow');end if;select id into p from app.people q where q.code=c and q.active;
 if p is null then insert into app.fails(ip) values(app.ip());delete from app.fails where at<now()-interval '1 day';return json_build_object('err','bad');end if;return app.session('c:'||p);end$$;
create function public.sp_out(tk text) returns void language sql security definer set search_path='' as $$delete from app.sessions where h=app.sha(tk)$$;

-- everything that changed on one site since the last time this phone asked
create function public.sp_pull(tk text, st text, since bigint) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);o text:=app.site_of(w);q json;r bigint;ok boolean;begin
 if w<>'owner' and o is null then raise sqlstate 'PT401' using message='signed_out';end if;
 if w='owner' then select data into q from app.docs where path='app/site';
 else select data into q from app.docs where path='app/site_'||o;end if;
 ok:=st is not null and (w='owner' or st=o);
 if not ok then return json_build_object('site',q,'on',(select v from app.cfg where k='owner_name'));end if;
 r:=greatest(since,coalesce((select max(rev) from app.docs where coll in('setup','sites/'||st||'/notes')),0),coalesce((select max(rev) from app.cells where site=st),0),coalesce((select max(rev) from app.people where site=st),0));
 return json_build_object('site',q,'on',(select v from app.cfg where k='owner_name'),'rev',r,
  'docs',(select coalesce(json_agg(json_build_array(path,data)),'[]') from app.docs where rev>since and (coll='sites/'||st||'/notes' or path in('setup/'||st||'_names','setup/'||st||'_counts'))),
  'cells',(select coalesce(json_object_agg(i,json_build_object('d',d,'u',u,'at',at,'by',by)),'{}') from app.cells where site=st and rev>since),
  'crew',case when exists(select 1 from app.people where site=st and rev>since) then (select json_object_agg(id,case when active then json_build_object('n',name,'b',blocks) else json_build_object('n',name,'b','[]'::json,'off',1) end) from app.people where site=st) end);end$$;

create function app.can_read(w text, p text) returns boolean language plpgsql stable set search_path='' as $$declare o text;begin
 if w='owner' then return true;end if;o:=app.site_of(w);if o is null then return false;end if;
 return starts_with(p,'sites/'||o||'/') or starts_with(p,'layouts/'||o||'_') or starts_with(p,'setup/'||o||'_') or starts_with(p||'/','logs/'||w||'/');end$$;
create function public.sp_get(tk text, p text) returns jsonb language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if not app.can_read(w,p) then perform app.deny();end if;return (select data from app.docs where path=p);end$$;
create function public.sp_list(tk text, c text, d1 text default null, d2 text default null) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if not app.can_read(w,c||'/') then perform app.deny();end if;
 return (select coalesce(json_agg(json_build_array(substr(path,length(c)+2),data)),'[]') from (select path,data from app.docs where coll=c and data is not null and (d1 is null or data->>'d'>=d1) and (d2 is null or data->>'d'<=d2) order by data->>'d' desc limit 3000) q);end$$;
create function public.sp_set(tk text, p text, d jsonb, patch boolean default false) returns void language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);o text:=app.site_of(w);a text[]:=string_to_array(p,'/');od jsonb;ob text;x jsonb:=d;begin
 if length(p)>200 or array_length(a,1)%2=1 or jsonb_typeof(d)<>'object' or length(d::text)>300000 then perform app.deny();end if;
 select q.data,q.by into od,ob from app.docs q where q.path=p;
 if patch then if od is null then perform app.deny();end if;x:=od||d;end if;
 if w<>'owner' then
  if o is null then perform app.deny();end if;
  if a[1]='sites' and a[2]=o and a[3] in('days','work') and array_length(a,1)=4 then if ob is not null and ob<>w then perform app.deny();end if;x:=x||jsonb_build_object('u',w);
  elsif a[1]='sites' and a[2]=o and a[3]='notes' and array_length(a,1)=4 then
   if od is not null then if not app.may(w,o,(od->>'i')::int) then perform app.deny();end if;x:=od||jsonb_build_object('ok',coalesce(x->'ok','false'::jsonb)='true'::jsonb);
   else if not app.may(w,o,(x->>'i')::int) then perform app.deny();end if;x:=x||jsonb_build_object('by',w);end if;
  elsif a[1]='logs' and a[2]=w and (array_length(a,1)=2 or a[3]=o and array_length(a,1)=4) then null;
  else perform app.deny();end if;
 elsif a[1] not in('sites','layouts','setup','logs','app') then perform app.deny();end if;
 insert into app.docs(path,coll,data,by,rev) values(p,array_to_string(a[1:array_length(a,1)-1],'/'),x,w,app.next()) on conflict(path) do update set data=excluded.data,by=case when a[3]='notes' then app.docs.by else excluded.by end,rev=excluded.rev,at=now();
 if p='app/site' then insert into app.docs(path,coll,data,by,rev) values('app/site_'||(x->>'id'),'app',x,w,app.next()) on conflict(path) do update set data=excluded.data,rev=excluded.rev;end if;end$$;
create function public.sp_del(tk text, p text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);o text:=app.site_of(w);q jsonb;begin
 select data into q from app.docs where path=p;if q is null then return;end if;
 if p!~'^sites/[^/]+/notes/[^/]+$' or w<>'owner' and (split_part(p,'/',2)<>o or o is null or not app.may(w,o,(q->>'i')::int)) then perform app.deny();end if;
 update app.docs set data=null,rev=app.next(),at=now() where path=p;end$$;
-- recording: each table is checked against the person's blocks here, whatever the page says
create function public.sp_cells(tk text, st text, t jsonb) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);e record;v bigint;ms bigint:=(extract(epoch from now())*1000)::bigint;bad int[]:='{}';begin
 if jsonb_typeof(t)<>'object' or length(t::text)>1500000 or w<>'owner' and st is distinct from app.site_of(w) then perform app.deny();end if;v:=app.next();
 for e in select key::int i,value x from jsonb_each(t) loop
  if not app.may(w,st,e.i) then bad:=bad||e.i;continue;end if;
  if jsonb_typeof(e.x->'d')<>'array' or jsonb_array_length(e.x->'d')<>4 or jsonb_typeof(e.x->'u')<>'array' or jsonb_array_length(e.x->'u')<>4 or length(e.x::text)>4000 or (e.x->'d')::text!~'^\["[01+-]*", "[01+-]*", "[01+-]*", "[01+-]*"\]$' or (e.x->'u')::text!~'^\[\[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\]\]$' then perform app.deny();end if;
  insert into app.cells values(st,e.i,e.x->'d',e.x->'u',w,ms,v) on conflict(site,i) do update set d=excluded.d,u=excluded.u,by=excluded.by,at=excluded.at,rev=excluded.rev;
 end loop;return json_build_object('no',bad);end$$;

create function public.sp_blocks(tk text, st text, b int[]) returns void language plpgsql security definer set search_path='' as $$begin
 if app.who(tk)<>'owner' then perform app.deny();end if;insert into app.site_blocks values(st,sp_blocks.b) on conflict(site) do update set b=excluded.b;end$$;
create function public.sp_codes(tk text, st text) returns json language plpgsql security definer set search_path='' as $$begin
 if app.who(tk)<>'owner' then perform app.deny();end if;return (select coalesce(json_object_agg(id,code),'{}') from app.people where site=st and active);end$$;
create function public.sp_person(tk text, st text, pid text, name text, blocks jsonb, code text, active boolean) returns void language plpgsql security definer set search_path='' as $$declare c text;begin
 if app.who(tk)<>'owner' or pid!~'^[a-z0-9]{4,30}$' or length(trim(sp_person.name)) not between 1 and 40 or active and sp_person.code!~'^[A-Z0-9]{8}$' or not (sp_person.blocks='"all"'::jsonb or jsonb_typeof(sp_person.blocks)='array') or not exists(select 1 from app.site_blocks s where s.site=st) then perform app.deny();end if;
 select p.code into c from app.people p where p.id=pid;
 insert into app.people values(pid,st,trim(sp_person.name),case when active then sp_person.code end,sp_person.blocks,active,app.next()) on conflict(id) do update set name=excluded.name,code=excluded.code,blocks=excluded.blocks,active=excluded.active,rev=excluded.rev;
 -- a new code or a removal signs that person out everywhere
 if not active or c is distinct from sp_person.code then delete from app.sessions where who='c:'||pid;end if;end$$;
create function public.sp_photo(tk text) returns text language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);n text:=encode(extensions.gen_random_bytes(16),'hex');begin
 if w<>'owner' and (select coalesce(jsonb_array_length(nullif(blocks,'"all"'::jsonb)),1) from app.people where id=substr(w,3))=0 or (select count(*) from app.photos where by=w and made>now()-interval '1 day')>=300 then perform app.deny();end if;
 insert into app.photos(name,site,by) values(n,coalesce(app.site_of(w),''),w);return n;end$$;
create function public.sp_photo_del(tk text, n text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 update app.photos set del=true where name=n and (w='owner' or by=w);if not found then perform app.deny();end if;end$$;

create function app.photo_new(n text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from app.photos where name=n and not del and made>now()-interval '15 minutes')$$;
create function app.photo_gone(n text) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from app.photos where name=n and del)$$;
revoke execute on all functions in schema app from public;
do $$declare f record;begin for f in select p.oid::regprocedure s from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'sp\_%' loop
 execute 'revoke execute on function '||f.s||' from public, authenticated';execute 'grant execute on function '||f.s||' to anon';end loop;end$$;
grant usage on schema app to anon;grant execute on function app.photo_new(text),app.photo_gone(text) to anon;
