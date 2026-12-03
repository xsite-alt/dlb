-- Wave 8 full install: existing profiles are retained. Run this file in Supabase SQL Editor.
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 nickname text not null check (char_length(nickname) between 2 and 40),
 created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;
drop policy if exists "own profile read" on public.profiles;
create policy "own profile read" on public.profiles for select to authenticated using (auth.uid() = id);
drop policy if exists "own profile insert" on public.profiles;
create policy "own profile insert" on public.profiles for insert to authenticated with check (auth.uid() = id);
drop policy if exists "own profile update" on public.profiles;
create policy "own profile update" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);
grant select, insert, update on public.profiles to authenticated;

revoke all on public.profiles from anon;

-- Wave 3/4: optional public-facing profile fields; current RLS still allows owner only.
alter table public.profiles add column if not exists bio text not null default '' check (char_length(bio) <= 280);
alter table public.profiles add column if not exists favorite_hero text not null default '' check (char_length(favorite_hero) <= 60);
-- Run after profiles.sql. Enable anonymous sign-ins in Authentication first.
begin;
create table if not exists public.dl8_progress (
 user_id uuid primary key references auth.users(id) on delete cascade,
 xp bigint not null default 0, matches integer not null default 0, wins integer not null default 0
);
alter table public.dl8_progress enable row level security;
revoke all on public.dl8_progress from public,anon,authenticated;
grant select on public.dl8_progress to authenticated;
drop policy if exists dl8_progress_own on public.dl8_progress;
create policy dl8_progress_own on public.dl8_progress for select to authenticated using (auth.uid()=user_id);
create table if not exists public.dl8_rooms (
 code text primary key default upper(replace(gen_random_uuid()::text,'-','')),
 host uuid not null references auth.users(id) on delete cascade,
 title text not null, mode text not null, is_public boolean not null,
 capacity integer not null check(capacity between 2 and 6), rounds integer not null check(rounds between 1 and 10),
 budget integer not null check(budget between 100 and 100000), tiers jsonb not null,
 members jsonb not null default '[]', messages jsonb not null default '[]',
 state jsonb not null default '{}', phase text not null default 'lobby', rev integer not null default 0,
 updated_at timestamptz not null default now()
);
alter table public.dl8_rooms enable row level security;
revoke all on public.dl8_rooms from public, anon, authenticated;
create or replace function public.dl8_action(op text, payload jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
 u uuid := auth.uid(); guest boolean := coalesce((auth.jwt()->>'is_anonymous')::boolean,false);
 r public.dl8_rooms%rowtype; m jsonb; who jsonb; st jsonb; opts jsonb; deck jsonb; pick jsonb; result jsonb; msg jsonb;
 i integer; n integer; v integer; turn integer; roundno integer; idx integer; target integer; amount integer; firstbid integer; winner integer;
 mode_name text; name_text text; c text; role_team text; scores jsonb; money jsonb; picks jsonb; is_host boolean;
begin
 if op is null then raise exception 'Неизвестная операция'; end if;
 if u is null then raise exception 'Войдите в аккаунт или как гость'; end if;
 if octet_length(payload::text)>250000 then raise exception 'Слишком большой запрос'; end if;
 c := upper(coalesce(payload->>'code',''));
 if op='list' then
  return coalesce((select jsonb_agg(to_jsonb(q)) from (select code,title,mode,capacity,jsonb_array_length(members) as players from public.dl8_rooms where is_public and phase='lobby' and updated_at>now()-interval '1 day' and jsonb_array_length(members)<capacity order by updated_at desc limit 30) q),'[]');
 end if;
 if op='create' then
  if guest then raise exception 'Создать комнату может только зарегистрированный игрок'; end if;
  perform pg_advisory_xact_lock(hashtextextended(u::text,8));
  if (select count(*) from public.dl8_rooms where host=u and phase<>'done' and updated_at>now()-interval '1 day')>=5 then raise exception 'Не более пяти активных комнат'; end if;
  mode_name:=payload->>'mode';
  if mode_name is null or mode_name not in ('draft','auction','market','sabotage','sealed','risk','budget','veto','guess','cards','roulette') then raise exception 'Неизвестный режим'; end if;
  name_text:=left(trim(coalesce(payload->>'name','')),24); if name_text='' then name_text:='Хост'; end if;
  if jsonb_typeof(payload->'tiers') is distinct from 'array' or jsonb_array_length(payload->'tiers') not between 1 and 4 or exists(select 1 from jsonb_array_elements(payload->'tiers') x where x not in ('1','2','3','4')) then raise exception 'Неверные тиры'; end if;
  insert into public.dl8_rooms(host,title,mode,is_public,capacity,rounds,budget,tiers,members) values(u, left(coalesce(nullif(trim(payload->>'title'),''),'Комната'),48),mode_name,coalesce((payload->>'public')::boolean,false),(payload->>'capacity')::integer,(payload->>'rounds')::integer,(payload->>'budget')::integer,payload->'tiers',jsonb_build_array(jsonb_build_object('id',u,'name',name_text,'team','A','ready',false,'guest',false))) returning * into r;
 else
  select * into r from public.dl8_rooms where code=c and updated_at>now()-interval '1 day' for update;
  if not found then raise exception 'Комната не найдена или устарела'; end if;
  select value into who from jsonb_array_elements(r.members) where value->>'id'=u::text;
  if op='join' and who is null then
   if r.phase<>'lobby' or jsonb_array_length(r.members)>=r.capacity then raise exception 'Комната заполнена или игра началась'; end if;
   name_text:=left(trim(coalesce(payload->>'name','')),24); if name_text='' then name_text:='Гость'; end if;
   r.members:=r.members||jsonb_build_array(jsonb_build_object('id',u,'name',name_text,'team',case when jsonb_array_length(r.members)%2=0 then 'A' else 'B' end,'ready',false,'guest',guest));
  elsif who is null then raise exception 'Нет доступа к комнате'; end if;
  is_host:=r.host=u;
  if op='leave' then
   if is_host then delete from public.dl8_rooms where code=c; return '{}'::jsonb; end if;
   if r.phase='play' then raise exception 'Партия началась: можно вернуться по коду'; end if;
   select coalesce(jsonb_agg(value),'[]') into r.members from jsonb_array_elements(r.members) where value->>'id'<>u::text;
  elsif op='transfer' then
   if not is_host then raise exception 'Только хост'; end if;
   if not exists(select 1 from jsonb_array_elements(r.members) x join auth.users a on a.id=(x->>'id')::uuid where a.id=(payload->>'id')::uuid and not coalesce(a.is_anonymous,false)) then raise exception 'Новый хост должен иметь аккаунт и быть участником'; end if;
   r.host:=(payload->>'id')::uuid;
  elsif op in ('ready','team','kick','shuffle') then
   if r.phase<>'lobby' then raise exception 'Настройки заблокированы'; end if;
   if op in ('kick','shuffle') and not is_host then raise exception 'Только хост'; end if;
   if op='kick' then
    if payload->>'id'=u::text then raise exception 'Нельзя исключить себя'; end if;
    select coalesce(jsonb_agg(value),'[]') into r.members from jsonb_array_elements(r.members) where value->>'id'<>payload->>'id';
   elsif op='shuffle' then
    select jsonb_agg(value||jsonb_build_object('team',case when ord%2=1 then 'A' else 'B' end,'ready',false) order by ord) into r.members from (select value,row_number() over(order by random()) ord from jsonb_array_elements(r.members)) q;
   else
    if op='team' and (payload->>'team' is null or payload->>'team' not in ('A','B')) then raise exception 'Неизвестная команда'; end if;
    select jsonb_agg(case when value->>'id'=u::text then value||case when op='ready' then jsonb_build_object('ready',not (value->>'ready')::boolean) else jsonb_build_object('team',payload->>'team','ready',false) end else value end order by ord) into r.members from jsonb_array_elements(r.members) with ordinality x(value,ord);
   end if;
  elsif op='chat' then
   name_text:=left(trim(coalesce(payload->>'text','')),300); if name_text='' then raise exception 'Пустое сообщение'; end if;
   if exists(select 1 from jsonb_array_elements(r.messages) x where x->>'id'=u::text and (x->>'at')::timestamptz>clock_timestamp()-interval '1 second') then raise exception 'Слишком часто'; end if;
   r.messages:=r.messages||jsonb_build_array(jsonb_build_object('id',u,'name',who->>'name','text',name_text,'at',clock_timestamp()));
   if jsonb_array_length(r.messages)>80 then r.messages:=r.messages-0; end if;
  elsif op='start' then
   if not is_host or r.phase<>'lobby' then raise exception 'Запуск доступен хосту в лобби'; end if;
   n:=jsonb_array_length(r.members); if n<2 or exists(select 1 from jsonb_array_elements(r.members) x where not (x->>'ready')::boolean) then raise exception 'Нужны минимум два готовых игрока'; end if;
   if not exists(select 1 from jsonb_array_elements(r.members) x where x->>'team'='A') or not exists(select 1 from jsonb_array_elements(r.members) x where x->>'team'='B') then raise exception 'Нужны обе команды'; end if;
   -- The host supplies a compact catalog, server samples it. Never expose the future deck or hidden bids.
   if jsonb_typeof(payload->'deck') is distinct from 'array' or jsonb_array_length(payload->'deck')>700 then raise exception 'Некорректный каталог'; end if;
   if r.mode in ('cards','roulette') then
    select jsonb_agg(item order by random()) into deck from (select distinct on (x->>'id') jsonb_build_object('id',left(x->>'id',100),'name',left(x->>'name',100),'description',left(coalesce(x->>'description',''),500)) item from jsonb_array_elements(payload->'deck') x where x->>'id' is not null and x->>'name' is not null order by x->>'id') q;
    if coalesce(jsonb_array_length(deck),0)<(case when r.mode='cards' then 3 else n end) then raise exception 'Недостаточно карточек или героев'; end if;
   else
   select jsonb_agg(item order by random()) into deck from (select distinct on (x->>'id') jsonb_build_object('id',left(x->>'id',100),'name',left(x->>'name',100),'price',(x->>'price')::integer,'image','') item from jsonb_array_elements(payload->'deck') x where x->>'id' is not null and x->>'name' is not null and x->>'price' in ('800','1600','3200','6400') and r.tiers @> to_jsonb(case x->>'price' when '800' then 1 when '1600' then 2 when '3200' then 3 else 4 end) order by x->>'id') q;
   if coalesce(jsonb_array_length(deck),0)<(case when r.mode in ('auction','sealed') then 3*r.rounds else 3*n*r.rounds end) then raise exception 'Недостаточно предметов для этих настроек'; end if;
   end if;
   r.state:=jsonb_build_object('deck',deck,'step',0,'scores',jsonb_build_object('A',0,'B',0),'money',jsonb_build_object('A',r.budget,'B',r.budget),'picks','[]'::jsonb,'pending',null,'note','Партия началась'); r.phase:='play';
   if r.mode='guess' then r.state:=r.state||jsonb_build_object('answers',(select jsonb_agg(floor(random()*3)::integer) from generate_series(1,n*r.rounds))); end if;
   if r.mode='roulette' then
    picks:='[]'; for i in 0..n-1 loop m:=r.members->i; picks:=picks||jsonb_build_array((deck->i)||jsonb_build_object('player',m->>'name','team',m->>'team')); end loop;
    r.state:=r.state||jsonb_build_object('picks',picks,'note','Герои распределены между участниками'); r.phase:='done';
   end if;
  elsif op='move' then
   if r.phase<>'play' or (payload->>'rev')::integer is distinct from r.rev then raise exception 'Ход устарел, дождитесь обновления'; end if;
   st:=r.state; n:=jsonb_array_length(r.members); i:=(st->>'step')::integer; turn:=case when r.mode='veto' then (i/2+i%2)%n else i%n end; m:=r.members->turn;
   if m->>'id'<>u::text then raise exception 'Не ваш ход'; end if;
   role_team:=m->>'team'; v:=(payload->>'value')::integer; if v is null then raise exception 'Некорректный выбор'; end if;
   scores:=st->'scores'; money:=st->'money'; picks:=st->'picks';
   idx:=i*3; if r.mode in ('auction','sealed') then idx:=(i/n)*3; elsif r.mode='veto' then idx:=(i/2)*3; elsif r.mode='cards' then idx:=(i*3)%jsonb_array_length(st->'deck'); end if;
   if r.mode in ('auction','sealed') then
    if v<0 or v%100<>0 or v>(money->>role_team)::integer then raise exception 'Недопустимая ставка'; end if;
    st:=jsonb_set(st,'{pending}',coalesce(nullif(st->'pending','null'::jsonb),'[]'::jsonb)||jsonb_build_array(jsonb_build_object('seat',turn,'bid',v)));
    if turn=n-1 then
     select (x->>'seat')::integer,(x->>'bid')::integer into winner,amount from jsonb_array_elements(st->'pending') x order by (x->>'bid')::integer desc, random() limit 1;
     if amount>0 then m:=r.members->winner; role_team:=m->>'team'; pick:=st->'deck'->idx; money:=jsonb_set(money,array[role_team],to_jsonb((money->>role_team)::integer-amount)); scores:=jsonb_set(scores,array[role_team],to_jsonb((scores->>role_team)::integer+(pick->>'price')::integer)); picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team)); end if;
     st:=jsonb_set(st,'{pending}','null'); st:=jsonb_set(st,'{note}',to_jsonb(('Лот завершён; ставка победителя: '||amount)::text));
    end if;
   elsif r.mode='veto' then
    if v<0 or v>2 then raise exception 'Некорректная карта'; end if;
    if i%2=0 then st:=st||jsonb_build_object('pending',v,'note','Карта запрещена');
    else
     firstbid:=(st->>'pending')::integer; if v=firstbid then raise exception 'Карта запрещена'; end if;
     pick:=st->'deck'->(idx+v); scores:=jsonb_set(scores,array[role_team],to_jsonb((scores->>role_team)::integer+(pick->>'price')::integer)); picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team));
     m:=r.members->((i/2)%n); role_team:=m->>'team'; pick:=st->'deck'->(idx+3-v-firstbid); scores:=jsonb_set(scores,array[role_team],to_jsonb((scores->>role_team)::integer+(pick->>'price')::integer)); picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team)); st:=st||jsonb_build_object('pending',null,'note','Выбор и запрет завершены');
    end if;
   elsif r.mode='guess' then
    if v<0 or v>2 then raise exception 'Некорректный ответ'; end if;
    amount:=case when v=(st->'answers'->>i)::integer then 1 else 0 end; scores:=jsonb_set(scores,array[role_team],to_jsonb((scores->>role_team)::integer+amount));
    pick:=st->'deck'->idx; picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team,'correct',amount=1)); st:=st||jsonb_build_object('note',case when amount=1 then 'Верно!' else 'Правильный ответ: '||(pick->>'name') end);
   elsif r.mode='cards' then
    if v<0 or v>2 then raise exception 'Некорректная карточка'; end if;
    pick:=st->'deck'->((idx+v)%jsonb_array_length(st->'deck')); picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team)); st:=st||jsonb_build_object('note','Условие принято');
   else
    if v=-1 and r.mode in ('market','budget') then st:=jsonb_set(st,'{note}',to_jsonb((m->>'name'||' пропустил ход')::text));
    else
    if v<0 or v>2 then raise exception 'Некорректная карта'; end if;
    pick:=st->'deck'->(idx+v); amount:=(pick->>'price')::integer;
    if r.mode in ('market','budget') then
     if r.mode='market' then amount:=800*(2^v)::integer; end if;
     if amount>(money->>role_team)::integer then raise exception 'Недостаточно душ'; end if;
     money:=jsonb_set(money,array[role_team],to_jsonb((money->>role_team)::integer-amount));
    end if;
    if r.mode='sabotage' then role_team:=case role_team when 'A' then 'B' else 'A' end; end if;
    amount:=(pick->>'price')::integer;
    scores:=jsonb_set(scores,array[role_team],to_jsonb((scores->>role_team)::integer+amount)); picks:=picks||jsonb_build_array(pick||jsonb_build_object('player',m->>'name','team',role_team)); st:=jsonb_set(st,'{note}',to_jsonb((m->>'name'||' завершил ход')::text));
    end if;
   end if;
   st:=st||jsonb_build_object('step',i+1,'scores',scores,'money',money,'picks',picks); r.state:=st;
   if i+1>=n*r.rounds*(case when r.mode='veto' then 2 else 1 end) then
    r.phase:='done';
    -- Compare average received value per player for asymmetric teams (auction uses total value).
    if r.mode not in ('cards','roulette') then
     select count(*) into target from jsonb_array_elements(r.members) x where x->>'team'='A';
     firstbid:=(scores->>'A')::integer; amount:=(scores->>'B')::integer;
     if r.mode not in ('auction','sealed') then firstbid:=firstbid*(n-target); amount:=amount*target; end if;
     role_team:=case when firstbid=amount then 'draw' when (r.mode='sabotage' and firstbid<amount) or (r.mode<>'sabotage' and firstbid>amount) then 'A' else 'B' end;
     r.state:=r.state||jsonb_build_object('winner',role_team);
    end if;
    -- Casual XP only, not a trusted competitive ranking. Exactly once in the locked final move.
    if r.mode not in ('cards','roulette') then
    for m in select value from jsonb_array_elements(r.members) order by value->>'id' loop
     role_team:=m->>'team';
     amount:=case when r.state->>'winner'=role_team then 1 else 0 end;
     if exists(select 1 from auth.users a where a.id=(m->>'id')::uuid and not coalesce(a.is_anonymous,false)) then
      insert into public.dl8_progress(user_id,xp,matches,wins) values((m->>'id')::uuid,50+25*amount,1,amount)
      on conflict(user_id) do update set xp=dl8_progress.xp+excluded.xp,matches=dl8_progress.matches+1,wins=dl8_progress.wins+excluded.wins;
     end if;
    end loop;
    end if;
   end if;
  elsif op='configure' then
   if not is_host or r.phase<>'lobby' then raise exception 'Только хост в лобби'; end if;
   if (payload->>'capacity')::integer<jsonb_array_length(r.members) then raise exception 'В комнате уже больше игроков'; end if;
   if jsonb_typeof(payload->'tiers') is distinct from 'array' or jsonb_array_length(payload->'tiers') not between 1 and 4 or exists(select 1 from jsonb_array_elements(payload->'tiers') x where x not in ('1','2','3','4')) then raise exception 'Неверные тиры'; end if;
   r.capacity:=(payload->>'capacity')::integer; r.rounds:=(payload->>'rounds')::integer; r.budget:=(payload->>'budget')::integer; r.tiers:=payload->'tiers'; r.is_public:=coalesce((payload->>'public')::boolean,false);
   select jsonb_agg(value||'{"ready":false}'::jsonb order by ord) into r.members from jsonb_array_elements(r.members) with ordinality x(value,ord);
  elsif op='rematch' then
   if not is_host or r.phase<>'done' then raise exception 'Реванш доступен хосту после игры'; end if;
   r.phase:='lobby'; r.state:='{}'; select jsonb_agg(value||'{"ready":false}'::jsonb order by ord) into r.members from jsonb_array_elements(r.members) with ordinality x(value,ord);
  elsif op not in ('join','get') then raise exception 'Неизвестная операция'; end if;
  if op<>'get' then if op<>'chat' then r.rev:=r.rev+1; end if; update public.dl8_rooms set host=r.host,members=r.members,messages=r.messages,state=r.state,phase=r.phase,rev=r.rev,capacity=r.capacity,rounds=r.rounds,budget=r.budget,tiers=r.tiers,is_public=r.is_public,updated_at=now() where code=r.code; end if;
  if op='leave' then return '{}'::jsonb; end if;
 end if;
 st:=r.state; opts:='[]';
 if r.phase='play' then
  n:=jsonb_array_length(r.members); i:=(st->>'step')::integer; idx:=i*3; if r.mode in ('auction','sealed') then idx:=(i/n)*3; elsif r.mode='veto' then idx:=(i/2)*3; elsif r.mode='cards' then idx:=(i*3)%jsonb_array_length(st->'deck'); end if;
  if r.mode in ('auction','sealed') then opts:=jsonb_build_array(st->'deck'->idx);
  elsif r.mode='guess' then
   firstbid:=(st->'answers'->>i)::integer; opts:='[]'; for v in 0..2 loop opts:=opts||jsonb_build_array(jsonb_build_object('name',st->'deck'->(idx+((v-firstbid+3)%3))->>'name')); end loop;
  elsif r.mode='cards' then opts:=jsonb_build_array(st->'deck'->idx,st->'deck'->((idx+1)%jsonb_array_length(st->'deck')),st->'deck'->((idx+2)%jsonb_array_length(st->'deck')));
  elsif r.mode='risk' then opts:=jsonb_build_array(st->'deck'->idx,jsonb_build_object('name','Риск · скрытая карта'),jsonb_build_object('name','Риск · скрытая карта'));
  elsif r.mode in ('draft','market') then opts:='[{"name":"Скрытая карта 1"},{"name":"Скрытая карта 2"},{"name":"Скрытая карта 3"}]';
  else opts:=jsonb_build_array(st->'deck'->idx,st->'deck'->(idx+1),st->'deck'->(idx+2)); end if;
 end if;
 return (to_jsonb(r)-'state')||jsonb_build_object('state',(st-'deck'-'pending'-'answers')||jsonb_build_object('options',opts,'blocked',case when r.mode='veto' and r.phase='play' and i%2=1 then st->'pending' else 'null'::jsonb end,'clue_id',case when r.mode='guess' and r.phase='play' then st->'deck'->idx->>'id' else null end));
end; $$;
revoke all on function public.dl8_action(text,jsonb) from public,anon;
grant execute on function public.dl8_action(text,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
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
