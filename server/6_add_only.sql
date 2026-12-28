-- a foreman only adds. What is already recorded stays, and two phones that worked on one table are joined.
create function app.join_d(o text, n text) returns text language sql immutable set search_path='' as $$select case
 when o='+' or n='+' then '+' when o='-' then n when n='-' then o
 when length(o)<>length(n) then case when length(replace(o,'0',''))>length(replace(n,'0','')) then o else n end
 else (select string_agg(case when substr(o,i,1)='1' or substr(n,i,1)='1' then '1' else '0' end,'' order by i) from generate_series(1,length(o)) i) end$$;
create function app.join_u(o jsonb, n jsonb) returns jsonb language sql immutable set search_path='' as $$select jsonb_build_array(greatest((o->>0)::int,(n->>0)::int),case when (n->>1)::int=0 then (o->>1)::int else (n->>1)::int end)$$;
create or replace function public.sp_cells(tk text, st text, t jsonb) returns json language plpgsql security definer set search_path='' as $$
declare w text:=app.who(tk);e record;v bigint;ms bigint:=(extract(epoch from now())*1000)::bigint;bad int[]:='{}';boss boolean:=app.boss_at(w,st);d1 jsonb;u1 jsonb;od jsonb;ou jsonb;begin
 if jsonb_typeof(t)<>'object' or length(t::text)>1500000 or app.role_at(w,st) is null then perform app.deny();end if;v:=app.next();
 for e in select key::int i,value x from jsonb_each(t) loop
  if not app.may(w,st,e.i) then bad:=bad||e.i;continue;end if;
  if jsonb_typeof(e.x->'d')<>'array' or jsonb_array_length(e.x->'d')<>4 or jsonb_typeof(e.x->'u')<>'array' or jsonb_array_length(e.x->'u')<>4 or length(e.x::text)>4000 or (e.x->'d')::text!~'^\["[01+-]*", "[01+-]*", "[01+-]*", "[01+-]*"\]$' or (e.x->'u')::text!~'^\[\[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\], \[[01], [0-2]\]\]$' then perform app.deny();end if;
  d1:=e.x->'d';u1:=e.x->'u';
  if not boss then select c.d,c.u into od,ou from app.cells c where c.site=st and c.i=e.i;
   if found then d1:=jsonb_build_array(app.join_d(od->>0,d1->>0),app.join_d(od->>1,d1->>1),app.join_d(od->>2,d1->>2),app.join_d(od->>3,d1->>3));u1:=jsonb_build_array(app.join_u(ou->0,u1->0),app.join_u(ou->1,u1->1),app.join_u(ou->2,u1->2),app.join_u(ou->3,u1->3));end if;end if;
  insert into app.cells values(st,e.i,d1,u1,w,ms,v) on conflict(site,i) do update set d=excluded.d,u=excluded.u,by=excluded.by,at=excluded.at,rev=excluded.rev;
 end loop;return json_build_object('no',bad);end$$;
-- comments are deleted by managers only
create or replace function public.sp_del(tk text, p text) returns void language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);q jsonb;begin
 select data into q from app.docs where path=p;if q is null then return;end if;
 if p!~'^sites/[^/]+/notes/[^/]+$' or not app.boss_at(w,split_part(p,'/',2)) then perform app.deny();end if;
 update app.docs set data=null,rev=app.next(),at=now() where path=p;end$$;
revoke execute on function app.join_d(text,text),app.join_u(jsonb,jsonb) from public;
