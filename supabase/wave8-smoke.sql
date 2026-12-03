-- OPTIONAL: Run in SQL Editor AFTER setup-wave8.sql and after two accounts exist.
-- All writes rolled back. Uses two existing registered accounts only to simulate JWT claims.
-- Checks RPC business rules, not live network, login, or direct RLS privileges.
begin;
do $$
declare a uuid; b uuid; r jsonb; room_id text; mode text; op text; deck jsonb; i integer; who uuid; v integer; caught boolean;
begin
 select id into a from auth.users where not coalesce(is_anonymous,false) order by created_at limit 1;
 select id into b from auth.users where not coalesce(is_anonymous,false) and id<>a order by created_at limit 1;
 if a is null or b is null then raise exception 'Нужны два зарегистрированных тестовых аккаунта'; end if;
 -- Avoid creating a sixth active room for a real host.
 if (select count(*) from public.dl8_rooms where host=a and phase<>'done' and updated_at>now()-interval '1 day')>=5 then raise exception 'Закройте лишние комнаты перед тестом'; end if;
 foreach mode in array array['draft','auction','sealed','market','sabotage','risk','budget','veto','guess','cards','roulette'] loop
  perform set_config('request.jwt.claim.sub',a::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','is_anonymous',false)::text,true);
  r:=public.dl8_action('create',jsonb_build_object('mode',mode,'name','TEST A','title','ROLLBACK TEST','public',false,'capacity',2,'rounds',2,'budget',12000,'tiers',jsonb_build_array(1,2,3,4))); room_id:=r->>'code';
  if exists(select 1 from jsonb_array_elements(public.dl8_action('list')) x where x->>'code'=room_id) then raise exception 'Приватная комната появилась в списке'; end if;
  perform set_config('request.jwt.claim.sub',b::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated','is_anonymous',false)::text,true);
  caught:=false; begin perform public.dl8_action('get',jsonb_build_object('code',room_id)); exception when others then caught:=true; end; if not caught then raise exception 'Посторонний прочитал комнату'; end if;
  r:=public.dl8_action('join',jsonb_build_object('code',room_id,'name','TEST B')); r:=public.dl8_action('ready',jsonb_build_object('code',room_id));
  perform set_config('request.jwt.claim.sub',a::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','is_anonymous',false)::text,true);
  r:=public.dl8_action('ready',jsonb_build_object('code',room_id));
  select jsonb_agg(jsonb_build_object('id',g::text,'name','Test '||g,'price',800,'description','Test')) into deck from generate_series(1,36) g;
  r:=public.dl8_action('start',jsonb_build_object('code',room_id,'deck',deck));
  i:=0;
  while r->>'phase'='play' loop
   if (r->'state') ?| array['deck','pending','answers'] then raise exception 'Раскрыты скрытые данные'; end if;
   who:=(r->'members'->(case when mode='veto' then (i/2+i%2)%2 else i%2 end)->>'id')::uuid;
   v:=case when mode in ('auction','sealed') then 100 when mode='veto' and i%2=1 then 1 else 0 end;
   perform set_config('request.jwt.claim.sub',who::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',who,'role','authenticated','is_anonymous',false)::text,true);
   r:=public.dl8_action('move',jsonb_build_object('code',room_id,'rev',r->'rev','value',v)); i:=i+1;
   if i>12 then raise exception 'Зацикливание %',mode; end if;
  end loop;
  if r->>'phase'<>'done' then raise exception 'Не завершилась игра %',mode; end if;
  perform set_config('request.jwt.claim.sub',a::text,true); perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','is_anonymous',false)::text,true);
  r:=public.dl8_action('leave',jsonb_build_object('code',room_id));
  raise notice 'PASS: %',mode;
 end loop;
end; $$;
rollback;
