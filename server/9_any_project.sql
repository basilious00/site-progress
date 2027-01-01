-- the people list also says what each person has in every project the reader manages, so one page can set them all
create or replace function public.sp_people(tk text, st text) returns json language plpgsql security definer set search_path='' as $$declare w text:=app.who(tk);begin
 if not app.boss_at(w,st) then perform app.deny();end if;
 return (select coalesce(json_object_agg(p.id,json_build_object('n',p.name,'u',p.uname,'s',p.state,'x',p.note,'at',(extract(epoch from p.code_at)*1000)::bigint,'in',a.pid is not null,
   'ac',(select coalesce(json_object_agg(b.site,json_build_object('r',b.role='manager','b',b.blocks)),'{}') from app.access b where b.pid=p.id and b.active and app.boss_at(w,b.site)),
   'pr',case when w='owner' then (select json_agg(coalesce(j.name,b.site)) from app.access b left join app.projects j on j.site=b.site where b.pid=p.id and b.active) end)),'{}')
  from app.people p left join app.access a on a.pid=p.id and a.site=st and a.active where p.state='pending' or p.state='ok' and (w='owner' or a.pid is not null));end$$;
