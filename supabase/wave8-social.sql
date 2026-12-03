-- Optional profile media and friends. Run after wave8.sql and profiles.sql.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('dl8-media','dl8-media',true,1048576,array['image/jpeg']) on conflict(id) do update set public=true,file_size_limit=1048576,allowed_mime_types=array['image/jpeg'];
drop policy if exists dl8_media_insert on storage.objects;
create policy dl8_media_insert on storage.objects for insert to authenticated with check(bucket_id='dl8-media' and (storage.foldername(name))[1]=auth.uid()::text and coalesce((auth.jwt()->>'is_anonymous')::boolean,false)=false and storage.filename(name) in ('avatar.jpg','banner.jpg'));
drop policy if exists dl8_media_update on storage.objects;
create policy dl8_media_update on storage.objects for update to authenticated using(bucket_id='dl8-media' and (storage.foldername(name))[1]=auth.uid()::text) with check(bucket_id='dl8-media' and (storage.foldername(name))[1]=auth.uid()::text and storage.filename(name) in ('avatar.jpg','banner.jpg'));
drop policy if exists dl8_media_read on storage.objects;
create policy dl8_media_read on storage.objects for select to authenticated using(bucket_id='dl8-media' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists dl8_media_delete on storage.objects;
create policy dl8_media_delete on storage.objects for delete to authenticated using(bucket_id='dl8-media' and (storage.foldername(name))[1]=auth.uid()::text);
alter table public.profiles add column if not exists avatar_version text not null default '';
alter table public.profiles add column if not exists banner_version text not null default '';
create table if not exists public.dl8_friends (
 a uuid not null references auth.users(id) on delete cascade,
 b uuid not null references auth.users(id) on delete cascade,
 requested_by uuid not null, accepted boolean not null default false,
 primary key(a,b), check(a<b),check(requested_by in (a,b))
);
create table if not exists public.dl8_invites(sender uuid not null references auth.users(id) on delete cascade, recipient uuid not null references auth.users(id) on delete cascade, room_code text not null references public.dl8_rooms(code) on delete cascade, created_at timestamptz not null default now(),primary key(sender,recipient,room_code));
alter table public.dl8_invites enable row level security;
revoke all on public.dl8_invites from public,anon,authenticated;
create table if not exists public.dl8_presence(user_id uuid primary key references auth.users(id) on delete cascade, seen_at timestamptz not null default now());
alter table public.dl8_friends enable row level security;
alter table public.dl8_presence enable row level security;
revoke all on public.dl8_friends,public.dl8_presence from public,anon,authenticated;
create or replace function public.dl8_social(op text,payload jsonb default '{}') returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); v uuid; f public.dl8_friends%rowtype;
begin
 if u is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,false) then raise exception 'Нужен аккаунт'; end if;
 if op in ('list','ping') then
  insert into public.dl8_presence(user_id) values(u) on conflict(user_id) do update set seen_at=now();
  if op='ping' then return '{}'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.nickname,'accepted',q.accepted,'incoming',q.requested_by<>u,'online',q.accepted and coalesce(pr.seen_at>now()-interval '90 seconds',false))) from public.dl8_friends q join public.profiles p on p.id=case when q.a=u then q.b else q.a end left join public.dl8_presence pr on pr.user_id=p.id where u in(q.a,q.b)),'[]');
 end if;
 if op='invites' then
  return coalesce((select jsonb_agg(jsonb_build_object('sender',i.sender,'name',p.nickname,'code',i.room_code,'title',r.title,'mode',r.mode)) from public.dl8_invites i join public.dl8_rooms r on r.code=i.room_code join public.profiles p on p.id=i.sender where i.recipient=u and i.created_at>now()-interval '1 day' and r.phase='lobby' and r.updated_at>now()-interval '1 day' and exists(select 1 from public.dl8_friends f where f.a=least(i.sender,u) and f.b=greatest(i.sender,u) and f.accepted)),'[]');
 end if;
 v:=(payload->>'id')::uuid;
 if v is null or v=u then raise exception 'Неверный код игрока'; end if;
 if op='invite' then
  if not exists(select 1 from public.dl8_friends where a=least(u,v) and b=greatest(u,v) and accepted) then raise exception 'Можно приглашать только друзей'; end if;
  if not exists(select 1 from public.dl8_rooms r where r.code=payload->>'code' and r.phase='lobby' and jsonb_array_length(r.members)<r.capacity and exists(select 1 from jsonb_array_elements(r.members) m where m->>'id'=u::text)) then raise exception 'Комната недоступна'; end if;
  insert into public.dl8_invites(sender,recipient,room_code) values(u,v,payload->>'code') on conflict(sender,recipient,room_code) do update set created_at=now();
 elsif op='dismiss' then
  delete from public.dl8_invites where sender=v and recipient=u and room_code=payload->>'code';
 elsif op='request' then
  if not exists(select 1 from public.profiles where id=v) then raise exception 'Игрок не найден'; end if;
  if (select count(*) from public.dl8_friends where u in(a,b))>=100 or (select count(*) from public.dl8_friends where v in(a,b))>=100 then raise exception 'Достигнут лимит друзей'; end if;
  insert into public.dl8_friends(a,b,requested_by) values(least(u,v),greatest(u,v),u) on conflict do nothing;
 elsif op='accept' then
  update public.dl8_friends set accepted=true where a=least(u,v) and b=greatest(u,v) and requested_by=v;
 elsif op='remove' then
  delete from public.dl8_friends where a=least(u,v) and b=greatest(u,v);
 else raise exception 'Неизвестная операция'; end if;
 return '{}'::jsonb;
end; $$;
revoke all on function public.dl8_social(text,jsonb) from public,anon;
grant execute on function public.dl8_social(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
