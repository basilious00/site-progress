-- user names and passwords for everyone, and a manager role. A code is now a one-time invitation.
alter table app.people add column uname text unique, add column pass text, add column role text not null default 'member' check(role in('member','manager')), add column code_at timestamptz not null default now();
create function app.boss(w text) returns boolean language sql stable set search_path='' as $$select w='owner' or exists(select 1 from app.people where id=substr(w,3) and active and role='manager')$$;
do $$declare f text;d text;begin
 foreach f in array array['app.may','app.can_read','public.sp_pull','public.sp_set','public.sp_del','public.sp_cells','public.sp_blocks','public.sp_photo','public.sp_photo_del'] loop
  d:=pg_get_functiondef(f::regproc);
  d:=replace(replace(replace(d,'app.who(tk)<>''owner''','not app.boss(app.who(tk))'),'w<>''owner''','not app.boss(w)'),'w=''owner''','app.boss(w)');
  d:=replace(d,'json_build_object(''n'',name,''b'',blocks)','json_build_object(''n'',name,''b'',blocks,''r'',role=''manager'')');execute d;end loop;end$$;
create or replace function app.session(w text) returns json language plpgsql set search_path='' as $$declare t text:=encode(extensions.gen_random_bytes(24),'hex');begin
 insert into app.sessions(h,who) values(app.sha(t),w);delete from app.sessions where seen<now()-interval '120 days';
 return json_build_object('t',t,'id',w,'o',app.boss(w),'m',w='owner','n',case when w='owner' then (select v from app.cfg where k='owner_name') else (select name from app.people where id=substr(w,3)) end,'s',app.site_of(w));end$$;
create function app.slow_name(u text) returns boolean language sql stable set search_path='' as $$select count(*)>=20 from app.fails where ip='u:'||u and at>now()-interval '10 minutes'$$;
create function app.miss(u text) returns json language plpgsql set search_path='' as $$begin
 insert into app.fails(ip) values(app.ip());if u is not null then insert into app.fails(ip) values('u:'||left(u,40));end if;delete from app.fails where at<now()-interval '1 day';return json_build_object('err','bad');end$$;
create function app.name_ok(u text) returns boolean language sql immutable set search_path='' as $$select u~'^[a-z0-9][a-z0-9._-]{2,23}$'$$;

create function public.sp_signin(uname text, pass text) returns json language plpgsql security definer set search_path='' as $$declare u text:=lower(trim(sp_signin.uname));i text;h text;begin
 if app.slow() or app.slow_name(u) then return json_build_object('err','slow');end if;
 if u=(select v from app.cfg where k='owner_user') then i:='owner';select v into h from app.cfg where k='owner';
 else select 'c:'||p.id,p.pass into i,h from app.people p where p.uname=u and p.active;end if;
 if h is null or length(sp_signin.pass)>70 or extensions.crypt(sp_signin.pass,h)<>h then return app.miss(u);end if;return app.session(i);end$$;
create function public.sp_invite(code text) returns json language plpgsql security definer set search_path='' as $$declare r record;begin
 if app.slow() then return json_build_object('err','slow');end if;
 select p.name,p.uname into r from app.people p where p.code=sp_invite.code and p.active and p.code_at>now()-interval '14 days';
 if not found then return app.miss(null);end if;return json_build_object('n',r.name,'u',r.uname);end$$;
create function public.sp_join(code text, pass text) returns json language plpgsql security definer set search_path='' as $$declare i text;begin
 if app.slow() then return json_build_object('err','slow');end if;if length(sp_join.pass) not between 8 and 70 then return json_build_object('err','short');end if;
 update app.people p set pass=extensions.crypt(sp_join.pass,extensions.gen_salt('bf',10)),code=null,rev=app.next() where p.code=sp_join.code and p.active and p.code_at>now()-interval '14 days' returning p.id into i;
 if i is null then return app.miss(null);end if;return app.session('c:'||i);end$$;
create function public.sp_newpass(tk text, old text, pass text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);h text;n text;begin
 if app.slow() then return json_build_object('err','slow');end if;if length(sp_newpass.pass) not between 8 and 70 or w='owner' and length(sp_newpass.pass)<10 then return json_build_object('err','short');end if;
 if w='owner' then select v into h from app.cfg where k='owner';else select p.pass into h from app.people p where p.id=substr(w,3);end if;
 if h is null or length(old)>70 or extensions.crypt(old,h)<>h then return app.miss(null);end if;n:=extensions.crypt(sp_newpass.pass,extensions.gen_salt('bf',10));
 if w='owner' then update app.cfg set v=n where k='owner';else update app.people p set pass=n where p.id=substr(w,3);end if;delete from app.sessions s where s.who=w and s.h<>app.sha(tk);return json_build_object('ok',true);end$$;
create function public.sp_crew(tk text, st text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if not app.boss(w) then perform app.deny();end if;return (select coalesce(json_object_agg(id,json_build_object('u',uname,'c',case when w='owner' or role='member' then code end,'in',pass is not null,'old',code_at<now()-interval '14 days')),'{}') from app.people where site=st and active);end$$;
drop function public.sp_person(text,text,text,text,jsonb,text,boolean);drop function public.sp_codes(text,text);drop function public.sp_login(text);
create function public.sp_person(tk text, st text, pid text, name text, uname text, role text, blocks jsonb, code text, active boolean) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);o record;u text:=lower(trim(sp_person.uname));had boolean;begin
 if not app.boss(w) or pid!~'^[a-z0-9]{4,30}$' or length(trim(sp_person.name)) not between 1 and 40 or sp_person.role not in('member','manager') or sp_person.code is not null and sp_person.code!~'^[A-Z0-9]{16}$' or not (sp_person.blocks='"all"'::jsonb or jsonb_typeof(sp_person.blocks)='array') or not exists(select 1 from app.site_blocks s where s.site=st) then perform app.deny();end if;
 select * into o from app.people p where p.id=pid;had:=found;
 -- only the main manager makes, changes or removes managers
 if w<>'owner' and (sp_person.role='manager' or had and o.role='manager') then perform app.deny();end if;
 if active then if not coalesce(app.name_ok(u),false) then return json_build_object('err','name');end if;
  if u=(select v from app.cfg where k='owner_user') or exists(select 1 from app.people p where p.uname=u and p.id<>pid) then return json_build_object('err','taken');end if;
  if not had and sp_person.code is null then perform app.deny();end if;else u:=null;end if;
 if not had then insert into app.people(id,site,name,uname,role,blocks,code,active,rev) values(pid,st,trim(sp_person.name),u,sp_person.role,sp_person.blocks,sp_person.code,active,app.next());
 else update app.people p set name=trim(sp_person.name),uname=u,role=sp_person.role,blocks=sp_person.blocks,active=sp_person.active,code=case when not sp_person.active then null else coalesce(sp_person.code,p.code) end,code_at=case when sp_person.code is null then p.code_at else now() end,pass=case when sp_person.active and sp_person.code is null then p.pass end,rev=app.next() where p.id=pid;
  -- a new invitation, a new role or a removal signs that person out everywhere
  if not active or sp_person.code is not null or o.role<>sp_person.role then delete from app.sessions where who='c:'||pid;end if;end if;
 return json_build_object('ok',true);end$$;
drop function public.sp_setup(text,text,text);
create function public.sp_setup(key text, name text, uname text, pass text) returns json language plpgsql security definer set search_path='' as $$declare u text:=lower(trim(sp_setup.uname));begin
 if app.slow() then return json_build_object('err','slow');end if;
 if not exists(select 1 from app.cfg where k='setup' and v=app.sha(sp_setup.key)) then return app.miss(null);end if;
 if length(pass) not between 10 and 70 or length(trim(name)) not between 1 and 40 then return json_build_object('err','short');end if;
 if not coalesce(app.name_ok(u),false) then return json_build_object('err','name');end if;if exists(select 1 from app.people p where p.uname=u) then return json_build_object('err','taken');end if;
 delete from app.cfg where k in('setup','owner','owner_name','owner_user');delete from app.sessions where who='owner';
 insert into app.cfg values('owner',extensions.crypt(pass,extensions.gen_salt('bf',10))),('owner_name',trim(name)),('owner_user',u);return app.session('owner');end$$;
revoke execute on all functions in schema app from public;grant execute on function app.photo_new(text),app.photo_gone(text) to anon;
do $$declare f record;begin for f in select p.oid::regprocedure s from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'sp\_%' loop
 execute 'revoke execute on function '||f.s||' from public, authenticated';execute 'grant execute on function '||f.s||' to anon';end loop;end$$;
