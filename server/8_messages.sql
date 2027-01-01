-- a manager writes to one person, several, or the whole team of a project; it arrives as a notification and stays in Messages
create table app.msgs(id bigint generated always as identity primary key, site text not null, by_w text not null, by_n text not null, tos text[] not null, every boolean not null, f boolean not null, x text not null, at timestamptz not null default now());
create index on app.msgs(site,at desc);
alter table app.msgs enable row level security;revoke all on app.msgs from public;
create function app.name_of(w text) returns text language sql stable set search_path='' as $$select case when w='owner' then (select v from app.cfg where k='owner_name') else (select name from app.people where id=substr(w,3)) end$$;
-- tos null is everyone in the project but the sender; f is the ready-made message, shown in each reader's language
create function public.sp_msg(tk text, st text, tos text[], x text, f boolean) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);t text:=left(btrim(coalesce(sp_msg.x,'')),300);l text[];q text;m text:=app.name_of(w);d jsonb;begin
 if not app.boss_at(w,sp_msg.st) then perform app.deny();end if;
 if not coalesce(sp_msg.f,false) and t='' then return json_build_object('err','empty');end if;
 if (select count(*) from app.msgs g where g.by_w=w and g.at>now()-interval '1 hour')>=40 then return json_build_object('err','slow');end if;
 select array_agg(z.i) into l from(select 'c:'||a.pid i from app.access a join app.people p on p.id=a.pid where a.site=sp_msg.st and a.active and p.state='ok' union select w) z where case when sp_msg.tos is null then z.i<>w else z.i=any(sp_msg.tos) end;
 if l is null then return json_build_object('err','nobody');end if;
 delete from app.msgs g where g.at<now()-interval '90 days';
 insert into app.msgs(site,by_w,by_n,tos,every,f,x) values(sp_msg.st,w,m,l,sp_msg.tos is null,coalesce(sp_msg.f,false),case when sp_msg.f then '' else t end);
 d:=jsonb_build_object('pr',(select name from app.projects p where p.site=sp_msg.st),'st',sp_msg.st,'by',m,'f',coalesce(sp_msg.f,false),'x',case when sp_msg.f then '' else t end);
 foreach q in array l loop perform app.tell(q,'msg',d);end loop;
 return json_build_object('n',cardinality(l),'off',(select coalesce(json_agg(app.name_of(i)),'[]') from unnest(l) i where not exists(select 1 from app.subs s where s.who=i)));end$$;
-- what was sent to me, and what I sent
create function public.sp_msgs(tk text, st text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if app.role_at(w,sp_msgs.st) is null then perform app.deny();end if;
 return (select coalesce(json_agg(json_build_object('by',g.by_n,'me',g.by_w=w,'to',case when g.by_w=w and not g.every then (select json_agg(app.name_of(i)) from unnest(g.tos) i) end,'f',g.f,'x',g.x,'at',(extract(epoch from g.at)*1000)::bigint) order by g.id desc),'[]') from(select * from app.msgs m where m.site=sp_msgs.st and (m.by_w=w or w=any(m.tos)) order by m.id desc limit 30) g);end$$;
revoke execute on function app.name_of(text),public.sp_msg(text,text,text[],text,boolean),public.sp_msgs(text,text) from public,anon,authenticated;
grant execute on function public.sp_msg(text,text,text[],text,boolean),public.sp_msgs(text,text) to anon;
