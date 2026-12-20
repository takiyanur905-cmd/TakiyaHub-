-- Admin review workflow for affiliate programs before they can receive referrals.
begin;

create index if not exists affiliate_programs_review_queue_idx
  on public.affiliate_programs(status,created_at asc);

create or replace function public.admin_list_affiliate_programs(
  p_status text default 'pending_review',p_limit integer default 50,p_offset integer default 0
)
returns table(
  id uuid,owner_id uuid,merchant_name text,program_name text,destination_url text,
  commission_bps integer,status text,created_at timestamptz
)
language plpgsql stable security definer set search_path=public,pg_temp
as $$
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','content_admin','seller_admin']) then
    raise exception 'affiliate program administrator required';
  end if;
  if p_status not in ('all','pending_review','active','paused','rejected')
    or p_limit not between 1 and 100 or p_offset<0 then raise exception 'invalid affiliate queue filter'; end if;
  return query
    select p.id,p.owner_id,p.merchant_name,p.program_name,p.destination_url,p.commission_bps,p.status,p.created_at
      from public.affiliate_programs p
     where p_status='all' or p.status=p_status
     order by p.created_at asc
     limit p_limit offset p_offset;
end;
$$;

create or replace function public.admin_review_affiliate_program(
  p_program_id uuid,p_decision text,p_reason text
)
returns void language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_program public.affiliate_programs%rowtype; v_status text;
begin
  if auth.uid() is null or not public.has_any_role(array['super_admin','content_admin','seller_admin']) then
    raise exception 'affiliate program administrator required';
  end if;
  if p_decision not in ('approved','rejected','paused') or length(trim(coalesce(p_reason,'')))<5 then
    raise exception 'invalid affiliate review decision';
  end if;
  select * into v_program from public.affiliate_programs where id=p_program_id for update;
  if not found then raise exception 'affiliate program not found'; end if;
  if v_program.owner_id=auth.uid() then raise exception 'program owner cannot review own program'; end if;
  if v_program.status='pending_review' and p_decision in ('approved','rejected') then
    v_status:=case when p_decision='approved' then 'active' else 'rejected' end;
  elsif v_program.status='active' and p_decision='paused' then
    v_status:='paused';
  elsif v_program.status='paused' and p_decision='approved' then
    v_status:='active';
  else
    raise exception 'affiliate program state does not allow this decision';
  end if;
  update public.affiliate_programs set status=v_status where id=p_program_id;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,before_data,after_data)
  values(auth.uid(),'affiliate_program.'||v_status,'affiliate_program',p_program_id,
    jsonb_build_object('status',v_program.status),
    jsonb_build_object('status',v_status,'reason',trim(p_reason)));
end;
$$;

revoke all on function public.admin_list_affiliate_programs(text,integer,integer) from public,anon;
revoke all on function public.admin_review_affiliate_program(uuid,text,text) from public,anon;
grant execute on function public.admin_list_affiliate_programs(text,integer,integer) to authenticated;
grant execute on function public.admin_review_affiliate_program(uuid,text,text) to authenticated;

commit;
