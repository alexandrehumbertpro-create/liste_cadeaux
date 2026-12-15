begin;
create table public.list_links (
 link_token uuid primary key default gen_random_uuid(),
 list_id uuid not null references public.lists(id) on delete cascade,
 person_ids uuid[] not null check (cardinality(person_ids)>0)
);
alter table public.list_links enable row level security;
revoke all on public.list_links from public, anon, authenticated;
grant select,insert on public.list_links to service_role;

create or replace function public.shared_list(token uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$declare l public.lists; scope public.list_links;
begin
 select * into scope from public.list_links where link_token=token;

 select * into l from public.lists where id=scope.list_id or (scope.list_id is null and share_token=token);if not found then return null;end if;
 return jsonb_build_object('id',l.id,'name',l.name,'slogan',l.slogan,'imageUrl',l.image_url,'archived',l.archived_at is not null,'gifts',case when l.archived_at is not null then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',i.title,'description',i.description,'specifications',i.specifications,'url',i.url,'imageUrl',i.image_url,'imageCredit',i.image_credit,'priceMin',i.price_min,'priceMax',i.price_max,'priority',p.priority,'recipient',r.name,'recipientId',r.id,'recipientColor',r.color,'createdAt',p.created_at,'collective',p.collective,'targetAmount',p.target_amount,'contributed',p.contributed,'reserved',p.reserved)) from public.proposals p join public.ideas i on i.id=p.idea_id join public.recipients r on r.id=p.recipient_id where (scope.list_id is null or r.id=any(scope.person_ids)) and r.deleted_at is null and p.archived_at is null and i.visibility='public' and (l.id=any(p.list_ids) or (p.is_global and not exists(select 1 from public.proposals override where override.id<>p.id and override.idea_id=p.idea_id and override.recipient_id is not distinct from p.recipient_id and l.id=any(override.list_ids))))),'[]'::jsonb) end);
end$$;
create or replace function public.reserve_gift(token uuid, gift uuid, guest_name text, guest_email text, contribution numeric default null) returns jsonb language plpgsql security definer set search_path=public as $$declare p public.proposals;i public.ideas;r public.reservations; scope public.list_links;
begin
 select * into scope from public.list_links where link_token=token;
 if scope.list_id is not null then
   select share_token into token from public.lists where id=scope.list_id;
 end if;
 select i1.* into i from public.ideas i1 join public.proposals p1 on p1.idea_id=i1.id where p1.id=gift for share of i1;
 perform 1 from public.lists where share_token=token and archived_at is null for share;
 select p1.* into p from public.proposals p1 join public.lists l on l.share_token=token and l.archived_at is null where p1.id=gift and (scope.list_id is null or p1.recipient_id=any(scope.person_ids)) and(p1.is_global or l.id=any(p1.list_ids)) for update of p1;
 if not found or not exists(select 1 from public.recipients where id=p.recipient_id and deleted_at is null) or p.archived_at is not null or p.reserved or (p.is_global and exists(select 1 from public.proposals override join public.lists l on l.share_token=token where override.id<>p.id and override.idea_id=p.idea_id and override.recipient_id is not distinct from p.recipient_id and l.id=any(override.list_ids))) then raise exception 'gift_unavailable';end if;
 if i.visibility<>'public' or p.recipient_id is null then raise exception 'gift_unavailable';end if;
 if guest_name is null or guest_email is null or length(trim(guest_name)) not between 1 and 100 or length(guest_email)>254 or guest_email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'invalid_guest';end if;
 if p.collective then if contribution is null or contribution<=0 or contribution<>round(contribution,2) or contribution>p.target_amount-p.contributed then raise exception 'invalid_contribution';end if;else contribution=null;end if;
 insert into public.reservations(proposal_id,name,email,amount) values(gift,trim(guest_name),lower(trim(guest_email)),contribution) returning * into r;
 update public.proposals set contributed=case when p.collective then p.contributed+contribution else 0 end,reserved=not p.collective or p.contributed+coalesce(contribution,0)>=p.target_amount where id=gift;
 insert into public.email_jobs(email,kind,payload) values(r.email,'reserved',jsonb_build_object('title',i.title,'accessToken',r.access_token,'recipient',(select name from public.recipients where id=p.recipient_id),'specifications',i.specifications,'priceMin',i.price_min,'priceMax',i.price_max,'url',i.url,'amount',r.amount));
 insert into public.email_jobs(email,kind,payload) select email,'admin_reserved',jsonb_build_object('title',i.title) from public.profiles where coalesce((preferences->>'email')::boolean,true);
 return jsonb_build_object('accessToken',r.access_token);
end$$;

commit;
