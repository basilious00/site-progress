-- several projects, sign-up with approval, and access given per project
alter table app.people alter column site set default '', add column state text not null default 'ok' check(state in('pending','ok','off')), add column note text;
create table app.access(pid text not null references app.people(id), site text not null, role text not null default 'member' check(role in('member','manager')), blocks jsonb not null default '[]', active boolean not null default true, rev bigint not null, primary key(pid,site));
create index on app.access(site,rev);
create table app.projects(site text primary key, name text not null, made timestamptz not null default now());
alter table app.access enable row level security;alter table app.projects enable row level security;
insert into app.access(pid,site,role,blocks,active,rev) select id,site,role,blocks,active,rev from app.people where site<>'';

create function app.role_at(w text, st text) returns text language sql stable set search_path='' as $$select case when w='owner' then 'main' else (select a.role from app.access a join app.people p on p.id=a.pid where a.pid=substr(w,3) and a.site=st and a.active and p.state='ok') end$$;
create function app.boss_at(w text, st text) returns boolean language sql stable set search_path='' as $$select coalesce(app.role_at(w,st) in('main','manager'),false)$$;
create or replace function app.boss(w text) returns boolean language sql stable set search_path='' as $$select w='owner' or exists(select 1 from app.access a join app.people p on p.id=a.pid where a.pid=substr(w,3) and a.active and a.role='manager' and p.state='ok')$$;
create or replace function app.may(w text, st text, n int) returns boolean language sql stable set search_path='' as $$
 select app.boss_at(w,st) or exists(select 1 from app.access a join app.people p on p.id=a.pid join app.site_blocks s on s.site=a.site where a.pid=substr(w,3) and a.site=st and a.active and p.state='ok' and n>=0 and s.b[n+1] is not null and (a.blocks='"all"'::jsonb or a.blocks @> to_jsonb(s.b[n+1])))$$;
create or replace function app.session(w text) returns json language plpgsql set search_path='' as $$declare t text:=encode(extensions.gen_random_bytes(24),'hex');begin
 insert into app.sessions(h,who) values(app.sha(t),w);delete from app.sessions where seen<now()-interval '120 days';
 return json_build_object('t',t,'id',w,'m',w='owner','n',case when w='owner' then (select v from app.cfg where k='owner_name') else (select name from app.people where id=substr(w,3)) end);end$$;
create function app.path_site(p text) returns text language sql immutable set search_path='' as $$select case split_part(p,'/',1) when 'sites' then split_part(p,'/',2) when 'layouts' then regexp_replace(split_part(p,'/',2),'_[0-9]+$','') when 'setup' then regexp_replace(split_part(p,'/',2),'_(names|counts)$','') when 'logs' then split_part(p,'/',3) else '' end$$;
create or replace function app.can_read(w text, p text) returns boolean language plpgsql stable set search_path='' as $$declare a text:=split_part(p,'/',1);s text:=app.path_site(p);begin
 if w='owner' then return true;end if;
 if a in('sites','layouts','setup') then return app.role_at(w,s) is not null;end if;
 if a='logs' then return starts_with(p||'/','logs/'||w||'/') or case when s<>'' then app.boss_at(w,s) else split_part(p,'/',2)='' and app.boss(w) end;end if;return false;end$$;

-- signing up: anyone may ask, nobody gets in until a manager approves
create function public.sp_signup(name text, uname text, pass text, note text) returns json language plpgsql security definer set search_path='' as $$declare u text:=lower(trim(sp_signup.uname));i text:='p'||encode(extensions.gen_random_bytes(8),'hex');begin
 if not exists(select 1 from app.cfg where k='owner') then perform app.deny();end if;
 if app.slow() or (select count(*) from app.fails where ip='s:'||app.ip() and at>now()-interval '1 hour')>=8 then return json_build_object('err','slow');end if;
 if (select count(*) from app.people where state='pending')>=200 then return json_build_object('err','full');end if;
 if length(trim(sp_signup.name)) not between 1 and 40 or length(sp_signup.note)>80 then perform app.deny();end if;if length(sp_signup.pass) not between 8 and 70 then return json_build_object('err','short');end if;
 if not coalesce(app.name_ok(u),false) then return json_build_object('err','name');end if;
 insert into app.fails(ip) values('s:'||app.ip());
 if u=(select v from app.cfg where k='owner_user') or exists(select 1 from app.people p where p.uname=u) then return json_build_object('err','taken');end if;
 insert into app.people(id,name,uname,pass,note,state,rev) values(i,trim(sp_signup.name),u,extensions.crypt(sp_signup.pass,extensions.gen_salt('bf',10)),nullif(trim(sp_signup.note),''),'pending',app.next());return app.session('c:'||i);end$$;
create or replace function public.sp_join(code text, pass text) returns json language plpgsql security definer set search_path='' as $$declare i text;begin
 if app.slow() then return json_build_object('err','slow');end if;if length(sp_join.pass) not between 8 and 70 then return json_build_object('err','short');end if;
 update app.people p set pass=extensions.crypt(sp_join.pass,extensions.gen_salt('bf',10)),code=null,rev=app.next() where p.code=sp_join.code and p.active and p.code_at>now()-interval '14 days' returning p.id into i;
 if i is null then return app.miss(null);end if;delete from app.sessions where who='c:'||i;return app.session('c:'||i);end$$;

create or replace function public.sp_pull(tk text, st text, since bigint) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);p record;z jsonb;r bigint;s0 text:='ok';nm text;begin
 if w<>'owner' then select q.state,q.name into p from app.people q where q.id=substr(w,3) and q.state<>'off';if not found then raise sqlstate 'PT401' using message='signed_out';end if;s0:=p.state;nm:=p.name;end if;
 z:=jsonb_build_object('state',s0,'n',nm,'on',(select v from app.cfg where k='owner_name'),'pend',case when app.boss(w) then (select count(*) from app.people where state='pending') else 0 end,
  'sites',(select coalesce(jsonb_agg(d.data||jsonb_build_object('role',app.role_at(w,d.data->>'id'),'name',coalesce(j.name,d.data->>'file'),'t',(select array_length(b,1) from app.site_blocks where site=d.data->>'id')) order by j.made),'[]') from app.docs d left join app.projects j on j.site=d.data->>'id' where d.coll='app' and d.path<>'app/site' and app.role_at(w,d.data->>'id') is not null));
 if st is null or app.role_at(w,st) is null then return z;end if;
 r:=greatest(since,coalesce((select max(rev) from app.docs where coll='sites/'||st||'/notes' or path in('setup/'||st||'_names','setup/'||st||'_counts')),0),coalesce((select max(rev) from app.cells where site=st),0),coalesce((select max(rev) from app.access where site=st),0));
 return z||jsonb_build_object('rev',r,
  'docs',(select coalesce(jsonb_agg(jsonb_build_array(path,data)),'[]') from app.docs where rev>since and (coll='sites/'||st||'/notes' or path in('setup/'||st||'_names','setup/'||st||'_counts'))),
  'cells',(select coalesce(jsonb_object_agg(i,jsonb_build_object('d',d,'u',u,'at',at,'by',by)),'{}') from app.cells where site=st and rev>since),
  'crew',case when exists(select 1 from app.access where site=st and rev>since) then (select jsonb_object_agg(a.pid,case when a.active then jsonb_build_object('n',q.name,'b',a.blocks,'r',a.role='manager') else jsonb_build_object('n',q.name,'b','[]'::jsonb,'off',1) end) from app.access a join app.people q on q.id=a.pid where a.site=st) end);end$$;

create or replace function public.sp_set(tk text, p text, d jsonb, patch boolean default false) returns void language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);a text[]:=string_to_array(p,'/');s text:=app.path_site(p);bs boolean;od jsonb;ob text;x jsonb:=d;begin
 if length(p)>200 or array_length(a,1)%2=1 or jsonb_typeof(d)<>'object' or length(d::text)>300000 then perform app.deny();end if;bs:=app.boss_at(w,s);
 select q.data,q.by into od,ob from app.docs q where q.path=p;
 if patch then if od is null then perform app.deny();end if;x:=od||d;end if;
 if a[1]='logs' then if a[2]<>w or not(array_length(a,1)=2 or array_length(a,1)=4 and app.role_at(w,s) is not null) then perform app.deny();end if;
 elsif w='owner' then if a[1] not in('sites','layouts','setup','app') then perform app.deny();end if;
 elsif app.role_at(w,s) is null then perform app.deny();
 elsif bs then if a[1] not in('sites','setup') then perform app.deny();end if;if a[3]='notes' and od is null then x:=x||jsonb_build_object('by',w);end if;
 elsif a[1]='sites' and a[3] in('days','work') and array_length(a,1)=4 then if ob is not null and ob<>w then perform app.deny();end if;x:=x||jsonb_build_object('u',w);
 elsif a[1]='sites' and a[3]='notes' and array_length(a,1)=4 then
  if od is not null then if not app.may(w,s,(od->>'i')::int) then perform app.deny();end if;x:=od||jsonb_build_object('ok',coalesce(x->'ok','false'::jsonb)='true'::jsonb);
  else if not app.may(w,s,(x->>'i')::int) then perform app.deny();end if;x:=x||jsonb_build_object('by',w);end if;
 else perform app.deny();end if;
 insert into app.docs(path,coll,data,by,rev) values(p,array_to_string(a[1:array_length(a,1)-1],'/'),x,w,app.next()) on conflict(path) do update set data=excluded.data,by=case when a[3]='notes' then app.docs.by else excluded.by end,rev=excluded.rev,at=now();
 if p='app/site' then insert into app.docs(path,coll,data,by,rev) values('app/site_'||(x->>'id'),'app',x,w,app.next()) on conflict(path) do update set data=excluded.data,rev=excluded.rev;
  insert into app.projects(site,name) values(x->>'id',left(coalesce(nullif(regexp_replace(x->>'file','\.dxf$','','i'),''),'Project'),60)) on conflict do nothing;end if;end$$;
create or replace function public.sp_del(tk text, p text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);q jsonb;begin
 select data into q from app.docs where path=p;if q is null then return;end if;
 if p!~'^sites/[^/]+/notes/[^/]+$' or not app.may(w,split_part(p,'/',2),(q->>'i')::int) then perform app.deny();end if;
 update app.docs set data=null,rev=app.next(),at=now() where path=p;end$$;
create or replace function public.sp_cells(tk text, st text, t jsonb) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);e record;v bigint;ms bigint:=(extract(epoch from now())*1000)::bigint;bad int[]:='{}';begin
 if jsonb_typeof(t)<>'object' or length(t::text)>1500000 or app.role_at(w,st) is null then perform app.deny();end if;v:=app.next();
 for e in select key::int i,value x from jsonb_each(t) loop
  if not app.may(w,st,e.i) then bad:=bad||e.i;continue;end if;
  if jsonb_typeof(e.x->'d')<>'array' or jsonb_array_length(e.x->'d')<>4 or jsonb_typeof(e.x->'u')<>'array' or jsonb_array_length(e.x->'u')<>4 or length(e.x::text)>4000 or (e.x->'d')::text!~'^\["[01+-]*", "[01+-]*", "[01+-]*", "[01+-]*"\]$' or (e.x->'u')::text!~'^\[\[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\]\]$' then perform app.deny();end if;
  insert into app.cells values(st,e.i,e.x->'d',e.x->'u',w,ms,v) on conflict(site,i) do update set d=excluded.d,u=excluded.u,by=excluded.by,at=excluded.at,rev=excluded.rev;
 end loop;return json_build_object('no',bad);end$$;
create or replace function public.sp_blocks(tk text, st text, b int[]) returns void language plpgsql security definer set search_path='' as $$begin
 if app.who(tk)<>'owner' then perform app.deny();end if;insert into app.site_blocks values(st,sp_blocks.b) on conflict(site) do update set b=excluded.b;end$$;
create or replace function public.sp_photo(tk text) returns text language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);n text:=encode(extensions.gen_random_bytes(16),'hex');begin
 if w<>'owner' and not exists(select 1 from app.access a join app.people p on p.id=a.pid where a.pid=substr(w,3) and a.active and p.state='ok' and (a.role='manager' or a.blocks<>'[]'::jsonb)) or (select count(*) from app.photos where by=w and made>now()-interval '1 day')>=300 then perform app.deny();end if;
 insert into app.photos(name,site,by) values(n,'',w);return n;end$$;

-- people: requests, approval, access to one project
create function public.sp_people(tk text, st text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if not app.boss_at(w,st) then perform app.deny();end if;
 return (select coalesce(json_object_agg(p.id,json_build_object('n',p.name,'u',p.uname,'s',p.state,'x',p.note,'at',(extract(epoch from p.code_at)*1000)::bigint,'in',a.pid is not null,'pr',case when w='owner' then (select json_agg(coalesce(j.name,b.site)) from app.access b left join app.projects j on j.site=b.site where b.pid=p.id and b.active) end)),'{}')
  from app.people p left join app.access a on a.pid=p.id and a.site=st and a.active where p.state='pending' or p.state='ok' and (w='owner' or a.pid is not null));end$$;
create function public.sp_grant(tk text, st text, pid text, name text, role text, blocks jsonb, active boolean) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);s0 text;n0 text;cur text;begin
 if not app.boss_at(w,st) or length(trim(sp_grant.name)) not between 1 and 40 or sp_grant.role not in('member','manager') or not (sp_grant.blocks='"all"'::jsonb or jsonb_typeof(sp_grant.blocks)='array') or not exists(select 1 from app.site_blocks s where s.site=st) then perform app.deny();end if;
 select p.state,p.name into s0,n0 from app.people p where p.id=sp_grant.pid;select a.role into cur from app.access a where a.pid=sp_grant.pid and a.site=st and a.active;
 if s0 is null or s0='off' or not sp_grant.active and cur is null then perform app.deny();end if;
 -- a project manager runs foremen in that project. Managers, and people already working elsewhere, are the main manager's to change
 if w<>'owner' and (sp_grant.role='manager' or cur='manager' or s0='ok' and cur is null or s0='ok' and trim(sp_grant.name)<>n0) then perform app.deny();end if;
 update app.people p set name=trim(sp_grant.name),state='ok',rev=app.next() where p.id=sp_grant.pid;
 insert into app.access(pid,site,role,blocks,active,rev) values(sp_grant.pid,st,sp_grant.role,sp_grant.blocks,sp_grant.active,app.next()) on conflict on constraint access_pkey do update set role=excluded.role,blocks=excluded.blocks,active=excluded.active,rev=excluded.rev;
 if trim(sp_grant.name)<>n0 then update app.access a set rev=app.next() where a.pid=sp_grant.pid;end if;return json_build_object('ok',true);end$$;
create function public.sp_reject(tk text, pid text) returns void language plpgsql security definer set search_path='' as $$begin
 if app.who(tk)<>'owner' then perform app.deny();end if;
 update app.people p set state='off',active=false,uname=null,pass=null,code=null,rev=app.next() where p.id=sp_reject.pid;
 update app.access a set active=false,rev=app.next() where a.pid=sp_reject.pid and a.active;delete from app.sessions where who='c:'||sp_reject.pid;end$$;
create function public.sp_reset(tk text, pid text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);c text:=upper(encode(extensions.gen_random_bytes(12),'hex'));u text;begin
 if w<>'owner' and (not exists(select 1 from app.access a where a.pid=sp_reset.pid and a.active) or exists(select 1 from app.access a where a.pid=sp_reset.pid and a.active and (a.role='manager' or not app.boss_at(w,a.site)))) then perform app.deny();end if;
 update app.people p set code=c,code_at=now() where p.id=sp_reset.pid and p.state='ok' returning p.uname into u;if u is null then perform app.deny();end if;return json_build_object('c',c,'u',u);end$$;
create function public.sp_project(tk text, st text, name text) returns void language plpgsql security definer set search_path='' as $$begin
 if app.who(tk)<>'owner' or length(trim(sp_project.name)) not between 1 and 60 or not exists(select 1 from app.projects j where j.site=st) then perform app.deny();end if;update app.projects j set name=trim(sp_project.name) where j.site=st;end$$;
revoke all on all tables in schema app from public;
revoke execute on all functions in schema app from public;grant execute on function app.photo_new(text),app.photo_gone(text) to anon;
do $$declare f record;begin for f in select p.oid::regprocedure s,p.proname n from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'sp\_%' loop
 execute 'revoke execute on function '||f.s||' from public, authenticated, anon';if f.n not in('sp_person','sp_crew','sp_owner') then execute 'grant execute on function '||f.s||' to anon';end if;end loop;end$$;
