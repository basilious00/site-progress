-- notifications: who asked for them on which phone, and what is waiting to be sent
create table app.subs(e text primary key, who text not null, h text not null, p text not null, a text not null, lang text not null default 'en', made timestamptz not null default now());
create index on app.subs(who);
create table app.outbox(id bigint generated always as identity primary key, who text not null, kind text not null, d jsonb not null, made timestamptz not null default now(), sent timestamptz);
create index on app.outbox(made) where sent is null;
alter table app.subs enable row level security;alter table app.outbox enable row level security;
create function app.tell(w text, k text, x jsonb) returns void language plpgsql set search_path='' as $$begin
 if exists(select 1 from app.subs where who=w) and (select count(*) from app.outbox where who=w and kind=k and made>now()-interval '1 hour')<30 then insert into app.outbox(who,kind,d) values(w,k,x);end if;end$$;
-- a notification that cannot be prepared never stops the work it is about
-- somebody asks to join: the main manager and the project managers hear about it
create function app.on_request() returns trigger language plpgsql security definer set search_path='' as $$declare x jsonb:=jsonb_build_object('n',new.name,'j',new.note,'c',(select count(*) from app.people where state='pending'));r record;begin
 perform app.tell('owner','req',x);for r in select distinct pid from app.access where role='manager' and active loop perform app.tell('c:'||r.pid,'req',x);end loop;return new;exception when others then return new;end$$;
create trigger on_request after insert on app.people for each row when (new.state='pending') execute function app.on_request();
-- somebody is let into a project
create function app.on_access() returns trigger language plpgsql security definer set search_path='' as $$begin
 if new.active and (tg_op='INSERT' or not old.active) then perform app.tell('c:'||new.pid,'ok',jsonb_build_object('pr',(select name from app.projects where site=new.site),'st',new.site));end if;return new;exception when others then return new;end$$;
create trigger on_access after insert or update on app.access for each row execute function app.on_access();
-- a client comment: the managers of that project, and the foremen of that block, but not its writer
create function app.on_note() returns trigger language plpgsql security definer set search_path='' as $$declare st text:=split_part(new.path,'/',2);x jsonb;r record;n int;b text:=to_jsonb(new)->>'by';begin
 n:=(new.data->>'i')::int;x:=jsonb_build_object('pr',(select name from app.projects where site=st),'st',st,'t',left(coalesce(new.data->>'nm',''),40),'s',new.data->'s','x',left(coalesce(new.data->>'x',''),160),'by',case when b='owner' then (select v from app.cfg where k='owner_name') else (select name from app.people where id=substr(b,3)) end);
 if b<>'owner' then perform app.tell('owner','note',x);end if;
 for r in select 'c:'||pid w from app.access where site=st and active loop if r.w<>b and app.may(r.w,st,n) then perform app.tell(r.w,'note',x);end if;end loop;return new;
 exception when others then return new;end$$;
create trigger on_note after insert on app.docs for each row when (new.coll like 'sites/%/notes') execute function app.on_note();

create function public.sp_push_key(tk text) returns text language plpgsql security definer set search_path='' as $$begin perform app.who(tk);return (select v from app.cfg where k='push_pub');end$$;
create function public.sp_sub(tk text, e text, p text, a text, lang text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 -- only the real push services of the phone makers
 if length(sp_sub.e)>1000 or sp_sub.e!~'^https://(fcm\.googleapis\.com|[a-z0-9-]+\.push\.apple\.com|[a-z0-9.-]+\.push\.services\.mozilla\.com|[a-z0-9.-]+\.notify\.windows\.com)/' or sp_sub.p!~'^[A-Za-z0-9_-]{80,100}$' or sp_sub.a!~'^[A-Za-z0-9_-]{16,32}$' then perform app.deny();end if;
 insert into app.subs(e,who,h,p,a,lang) values(sp_sub.e,w,app.sha(tk),sp_sub.p,sp_sub.a,case when sp_sub.lang='ar' then 'ar' else 'en' end) on conflict on constraint subs_pkey do update set who=excluded.who,h=excluded.h,p=excluded.p,a=excluded.a,lang=excluded.lang;
 delete from app.subs s where s.who=w and s.e not in(select q.e from app.subs q where q.who=w order by q.made desc limit 8);end$$;
create function public.sp_unsub(tk text, e text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin delete from app.subs s where s.e=sp_unsub.e and s.who=w;end$$;
create function public.sp_push_test(tk text) returns void language plpgsql security definer set search_path='' as $$begin perform app.tell(app.who(tk),'test','{}');end$$;
-- for the sender only: it holds the server key
create function public.sp_push_take(pub text, priv text) returns json language plpgsql security definer set search_path='' as $$declare l json;begin
 insert into app.cfg values('push_pub',pub),('push_priv',priv) on conflict do nothing;
 delete from app.subs s where not exists(select 1 from app.sessions q where q.h=s.h);delete from app.outbox where made<now()-interval '7 days';
 with t as(update app.outbox set sent=now() where id in(select id from app.outbox where sent is null and made>now()-interval '1 day' order by id limit 100 for update skip locked) returning who,kind,d)
 select json_agg(json_build_object('e',s.e,'p',s.p,'a',s.a,'l',s.lang,'k',t.kind,'d',t.d)) into l from t join app.subs s on s.who=t.who;
 return json_build_object('pub',(select v from app.cfg where k='push_pub'),'priv',(select v from app.cfg where k='push_priv'),'l',coalesce(l,'[]'));end$$;
create function public.sp_push_gone(l text[]) returns void language sql security definer set search_path='' as $$delete from app.subs where e=any(l)$$;
revoke all on all tables in schema app from public;
revoke execute on all functions in schema app from public;grant execute on function app.photo_new(text),app.photo_gone(text) to anon;
revoke execute on function public.sp_push_take(text,text),public.sp_push_gone(text[]),public.sp_push_key(text),public.sp_sub(text,text,text,text,text),public.sp_unsub(text,text),public.sp_push_test(text) from public,anon,authenticated;
grant execute on function public.sp_push_take(text,text),public.sp_push_gone(text[]) to service_role;
grant execute on function public.sp_push_key(text),public.sp_sub(text,text,text,text,text),public.sp_unsub(text,text),public.sp_push_test(text) to anon;
