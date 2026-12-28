-- a foreman may take back what he himself recorded, for ten minutes. After that only a manager can.
create table app.adds(id bigint generated always as identity primary key, site text not null, i int not null, who text not null, at timestamptz not null default now(), d jsonb not null, u jsonb not null);
create index on app.adds(site,i);create index on app.adds(at);
alter table app.adds enable row level security;revoke all on app.adds from public;
-- the parts in a that are not in b; "other" is the answer when the two cannot be compared
create function app.less(a text, b text, other text) returns text language sql immutable set search_path='' as $$select case
 when a='-' or b='+' then '-' when b='-' then a when a='+' then translate(b,'01','10') when length(a)<>length(b) then other
 else (select string_agg(case when substr(a,k,1)='1' and substr(b,k,1)<>'1' then '1' else '0' end,'' order by k) from generate_series(1,length(a)) k) end$$;
create or replace function public.sp_cells(tk text, st text, t jsonb) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);e record;r record;v bigint;ms bigint:=(extract(epoch from now())*1000)::bigint;bad int[]:='{}';boss boolean:=app.boss_at(w,st);d1 jsonb;u1 jsonb;od jsonb;ou jsonb;x text;m text;q int;p int;c int;md jsonb;mu jsonb;rd text[];rt int[];rc int[];begin
 if jsonb_typeof(t)<>'object' or length(t::text)>1500000 or app.role_at(w,st) is null then perform app.deny();end if;v:=app.next();
 delete from app.adds where at<now()-interval '10 minutes';
 for e in select key::int i,value x from jsonb_each(t) loop
  if not app.may(w,st,e.i) then bad:=bad||e.i;continue;end if;
  if jsonb_typeof(e.x->'d')<>'array' or jsonb_array_length(e.x->'d')<>4 or jsonb_typeof(e.x->'u')<>'array' or jsonb_array_length(e.x->'u')<>4 or length(e.x::text)>4000 or (e.x->'d')::text!~'^\["[01+-]*", "[01+-]*", "[01+-]*", "[01+-]*"\]$' or (e.x->'u')::text!~'^\[\[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\]\]$' then perform app.deny();end if;
  d1:=e.x->'d';u1:=e.x->'u';
  if boss then delete from app.adds a where a.site=st and a.i=e.i;
  else
   select z.d,z.u into od,ou from app.cells z where z.site=st and z.i=e.i;if not found then od:='["-","-","-","-"]';ou:='[[0,0],[0,0],[0,0],[0,0]]';end if;
   -- what this person added here in the last ten minutes
   rd:='{-,-,-,-}';rt:='{0,0,0,0}';rc:='{0,0,0,0}';
   for r in select a.d,a.u from app.adds a where a.site=st and a.i=e.i and a.who=w loop for q in 0..3 loop rd[q+1]:=app.join_d(rd[q+1],r.d->>q);rt[q+1]:=greatest(rt[q+1],(r.u->q->>0)::int);rc[q+1]:=greatest(rc[q+1],(r.u->q->>1)::int);end loop;end loop;
   md:='[]';mu:='[]';
   for q in 0..3 loop
    -- everything else stays, whatever was sent
    x:=app.join_d(d1->>q,app.less(od->>q,rd[q+1],od->>q));m:=app.less(x,od->>q,'-');d1:=jsonb_set(d1,array[q::text],to_jsonb(x));md:=md||to_jsonb(m);
    p:=case when rt[q+1]=1 then (u1->q->>0)::int else greatest((ou->q->>0)::int,(u1->q->>0)::int) end;c:=case when (u1->q->>1)::int=0 and rc[q+1]=0 then (ou->q->>1)::int else (u1->q->>1)::int end;
    u1:=jsonb_set(u1,array[q::text],jsonb_build_array(p,c));mu:=mu||jsonb_build_array(jsonb_build_array(greatest(0,p-(ou->q->>0)::int),case when c>0 and (ou->q->>1)::int=0 then 1 else 0 end));
   end loop;
   if md::text~'[1+]' or mu::text~'1' then
    -- a part added again belongs to whoever added it last
    for r in select a.id,a.d,a.u from app.adds a where a.site=st and a.i=e.i and a.who<>w loop
     update app.adds a set d=(select jsonb_agg(app.less(r.d->>k,md->>k,'-') order by k) from generate_series(0,3) k),u=(select jsonb_agg(jsonb_build_array(greatest(0,(r.u->k->>0)::int-(mu->k->>0)::int),greatest(0,(r.u->k->>1)::int-(mu->k->>1)::int)) order by k) from generate_series(0,3) k) where a.id=r.id;end loop;
    insert into app.adds(site,i,who,d,u) values(st,e.i,w,md,mu);end if;
  end if;
  insert into app.cells values(st,e.i,d1,u1,w,ms,v) on conflict(site,i) do update set d=excluded.d,u=excluded.u,by=excluded.by,at=excluded.at,rev=excluded.rev;
 end loop;return json_build_object('no',bad);end$$;
revoke execute on function app.less(text,text,text) from public;
