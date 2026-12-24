\set ON_ERROR_STOP on
begin;

insert into auth.users(id,raw_user_meta_data)
values
 ('99100000-0000-0000-0000-000000000001','{"display_name":"Phase 3 Customer"}'),
 ('99100000-0000-0000-0000-000000000002','{"display_name":"Phase 3 Seller"}'),
 ('99100000-0000-0000-0000-000000000003','{"display_name":"Phase 3 Admin"}'),
 ('99100000-0000-0000-0000-000000000004','{"display_name":"Other Customer"}'),
 ('99100000-0000-0000-0000-000000000005','{"display_name":"Erasure Test Seller"}'),
 ('99100000-0000-0000-0000-000000000006','{"display_name":"Erasure Test Customer"}')
on conflict(id) do nothing;
-- This is disposable fixture setup: assign synthetic roles before testing client RLS.
alter table public.profiles disable trigger guard_profile_update_takiyahub;
update public.profiles set role='seller' where id='99100000-0000-0000-0000-000000000002';
update public.profiles set role='admin' where id='99100000-0000-0000-0000-000000000003';
update public.profiles set role='seller' where id='99100000-0000-0000-0000-000000000005';
alter table public.profiles enable trigger guard_profile_update_takiyahub;


-- Synthetic verified service order fixture; disposable PostgreSQL transaction only.
insert into public.products(id,seller_id,title,slug,summary,description,category,price_minor,currency,delivery_type,status,published_at)
values('99200000-0000-0000-0000-000000000001','99100000-0000-0000-0000-000000000002','Demo Design Service','demo-design-service','A verified demo design service','A synthetic service fixture for service review release gate.','design',10000,'BDT','service','published',now());
insert into public.orders(id,customer_id,status,currency,subtotal_minor,commission_minor,total_minor)
values('99200000-0000-0000-0000-000000000002','99100000-0000-0000-0000-000000000001','completed','BDT',10000,0,10000);
insert into public.order_items(id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)
values('99200000-0000-0000-0000-000000000003','99200000-0000-0000-0000-000000000002','99200000-0000-0000-0000-000000000001','99100000-0000-0000-0000-000000000002','Demo Design Service',10000,1,10000);
insert into public.payment_records(order_id,provider,provider_reference,amount_minor,currency,status)
values('99200000-0000-0000-0000-000000000002','ci-fixture','phase3-service-review-verified',10000,'BDT','verified');
-- A refund request for a different line item must not block this service review.
insert into public.order_items(id,order_id,product_id,seller_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor)
values('99200000-0000-0000-0000-000000000013','99200000-0000-0000-0000-000000000002','99200000-0000-0000-0000-000000000001','99100000-0000-0000-0000-000000000002','Other service line',1000,1,1000);
insert into public.refund_requests(id,payment_record_id,order_id,customer_id,amount_minor,status,customer_reason)
values('99200000-0000-0000-0000-000000000014',
 (select id from public.payment_records where provider_reference='phase3-service-review-verified'),
 '99200000-0000-0000-0000-000000000002','99100000-0000-0000-0000-000000000001',500,'requested','Refund for other line item');
insert into public.refund_request_items(refund_request_id,order_item_id,seller_id,delivery_type_snapshot,eligibility_class,amount_minor)
values('99200000-0000-0000-0000-000000000014','99200000-0000-0000-0000-000000000013','99100000-0000-0000-0000-000000000002','service','standard',500);
insert into public.service_delivery_events(order_item_id,seller_id,actor_id,event_type,note)
values
 ('99200000-0000-0000-0000-000000000003','99100000-0000-0000-0000-000000000002','99100000-0000-0000-0000-000000000002','started','Synthetic service work started'),
 ('99200000-0000-0000-0000-000000000003','99100000-0000-0000-0000-000000000002','99100000-0000-0000-0000-000000000002','completed','Synthetic service work completed');

-- Customer can submit a classified listing for moderation; it is not public before Admin approval.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
insert into public.classified_listings(owner_id,title,description,category,district,price_minor,status)
values('99100000-0000-0000-0000-000000000001','Used study desk','A clean used study desk in good condition.','furniture','Cumilla',250000,'pending_review');
do $classified_acl$
begin
 if (select count(*) from public.classified_listings where status='pending_review')<>1 then
   raise exception 'Owner cannot read own classified pending-review listing';
 end if;
 if has_table_privilege('anon','public.classified_listings','INSERT') then
   raise exception 'Anonymous users must not create classified listings';
 end if;
end $classified_acl$;
reset role;


-- Seller-owned Phase 3 records are created to verify complete erasure/anonymization.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000005',true);
insert into public.classified_listings(owner_id,title,description,category,district,status)
values('99100000-0000-0000-0000-000000000005','Seller test listing','A seller-owned listing used to test account erasure handling.','goods','Dhaka','pending_review');
insert into public.business_directory_listings(owner_id,business_name,category,description,district,status)
values('99100000-0000-0000-0000-000000000005','Erasure Test Studio','design','A business listing used to test account erasure handling.','Dhaka','pending_review');
insert into public.business_directory_listings(owner_id,business_name,category,description,district,status)
values('99100000-0000-0000-0000-000000000005','Other Seller Business','design','A separately owned published business used for job association isolation tests.','Dhaka','pending_review');
insert into public.job_posts(employer_id,title,description,employment_type,workplace,district,status)
values('99100000-0000-0000-0000-000000000005','Erasure Test Job','A job listing used to test account erasure handling safely.','full_time','onsite','Dhaka','pending_review');
reset role;

-- Seller submits a directory profile and job post for moderation.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000002',true);
insert into public.business_directory_listings(owner_id,business_name,category,description,district,public_phone,status)
values('99100000-0000-0000-0000-000000000002','Demo Design Studio','design','A design studio offering branding and web design services.','Dhaka','01700000000','pending_review');
insert into public.job_posts(employer_id,title,description,employment_type,workplace,district,status)
values('99100000-0000-0000-0000-000000000002','Junior Graphic Designer','Create brand assets and digital designs for customer projects.','full_time','onsite','Dhaka','pending_review');
insert into public.job_posts(employer_id,title,description,employment_type,workplace,district,status)
values('99100000-0000-0000-0000-000000000002','Draft Ownership Test Job','A draft job used to test business listing ownership constraints.','full_time','onsite','Dhaka','draft');
reset role;

-- Only Admin may publish submitted directory and job listings.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000003',true);
do $admin_review$
declare v_business uuid; v_other_business uuid; v_job uuid; v_classified uuid;
begin
 select id into v_business from public.business_directory_listings where business_name='Demo Design Studio';
 select id into v_other_business from public.business_directory_listings where business_name='Other Seller Business';
 select id into v_job from public.job_posts where title='Junior Graphic Designer';
 select id into v_classified from public.classified_listings where title='Used study desk';
 if has_function_privilege('anon','public.review_phase3_listing(text,uuid,boolean,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.review_phase3_listing(text,uuid,boolean,text)','EXECUTE') then
  raise exception 'Phase 3 listing moderation RPC execution ACL is not least-privilege';
 end if;
 -- NULL listing type must not fall through to the job-post moderation branch.
 begin
  perform public.review_phase3_listing(null,v_job,true,null);
  raise exception 'NULL listing type unexpectedly accepted';
 exception when others then if sqlerrm='NULL listing type unexpectedly accepted' then raise; end if; end;
 if not exists(select 1 from public.job_posts where id=v_job and status='pending_review') then
  raise exception 'NULL listing type changed a job listing';
 end if;
 begin
  perform public.review_phase3_listing('job',v_job,null,null);
  raise exception 'NULL approval decision unexpectedly accepted';
 exception when others then if sqlerrm='NULL approval decision unexpectedly accepted' then raise; end if; end;
 perform public.review_phase3_listing('business',v_business,true,null);
 perform public.review_phase3_listing('business',v_other_business,true,null);
 perform public.review_phase3_listing('job',v_job,true,null);
 perform public.review_phase3_listing('classified',v_classified,true,null);
 if not exists(select 1 from public.business_directory_listings where id=v_business and status='published' and verified_at is not null) then
   raise exception 'Business directory approval did not publish and verify listing';
 end if;
 if not exists(select 1 from public.business_directory_listings where id=v_other_business and status='published') then
   raise exception 'Other seller business fixture was not published';
 end if;
 if not exists(select 1 from public.job_posts where id=v_job and status='published') then
   raise exception 'Job approval did not publish listing';
 end if;
 if not exists(select 1 from public.classified_listings where id=v_classified and status='published') then
   raise exception 'Classified approval did not publish listing';
 end if;
end $admin_review$;
reset role;

-- Employers may associate a job only with their own published business listing.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000002',true);
do $job_business_ownership_guard$
declare v_job uuid; v_own_business uuid; v_other_business uuid;
begin
 select id into v_job from public.job_posts where title='Draft Ownership Test Job';
 select id into v_own_business from public.business_directory_listings where business_name='Demo Design Studio';
 select id into v_other_business from public.business_directory_listings where business_name='Other Seller Business';

 begin
   update public.job_posts set business_listing_id=v_other_business where id=v_job;
   if found then raise exception 'Employer attached a job to another seller business listing'; end if;
 exception when insufficient_privilege then null;
 end;

 if not exists(select 1 from public.job_posts where id=v_job and business_listing_id is null) then
   raise exception 'Rejected cross-owner association changed the job business listing';
 end if;

 update public.job_posts set business_listing_id=v_own_business where id=v_job;
 if not found then raise exception 'Employer could not associate a job with their own published business listing'; end if;
end
$job_business_ownership_guard$;
reset role;

-- Authenticated lead form must retain explicit consent and expose lead PII only to involved parties.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
do $lead_submit$
declare v_business uuid; v_lead uuid;
begin
 select id into v_business from public.business_directory_listings where business_name='Demo Design Studio';
 if has_function_privilege('anon','public.submit_business_lead(uuid,text,text,text,text,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.submit_business_lead(uuid,text,text,text,text,text)','EXECUTE') then
  raise exception 'Business lead RPC execution ACL is not least-privilege';
 end if;
 v_lead:=public.submit_business_lead(v_business,'Demo Customer','customer@example.test','01711111111',
   'Please contact me about a branding project.','আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।');
 if not exists(select 1 from public.business_leads where id=v_lead
   and consented_at is not null and consent_text='আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।' and submitter_id=auth.uid()) then
   raise exception 'Lead consent evidence was not persisted';
 end if;
end $lead_submit$;
reset role;

-- Customer can apply to a published job; application PII is not publicly readable.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
insert into public.job_applications(job_id,applicant_id,cover_note,contact_email,consent_text,consented_at,created_at)
select id,'99100000-0000-0000-0000-000000000001','I have relevant experience and would like to apply.','customer@example.test','আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।',
 '2000-01-01'::timestamptz,'2000-01-01'::timestamptz
from public.job_posts where title='Junior Graphic Designer';
do $application_consent_stamp$
begin
 if not exists(select 1 from public.job_applications
   where applicant_id=auth.uid()
    and consented_at>statement_timestamp()-interval '1 minute'
    and consented_at<=statement_timestamp()
    and created_at>statement_timestamp()-interval '1 minute'
    and created_at<=statement_timestamp()) then
  raise exception 'Job application consent and creation timestamps were not server-generated';
 end if;
end $application_consent_stamp$;
do $private_data$
begin
 if has_table_privilege('anon','public.job_applications','SELECT')
    or has_table_privilege('anon','public.business_leads','SELECT') then
   raise exception 'Anonymous role can read private application or lead data';
 end if;
 if has_column_privilege('authenticated','public.business_leads','business_listing_id','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','submitter_id','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','contact_name','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','contact_email','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','contact_phone','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','message','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','consent_text','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','consented_at','UPDATE')
    or has_column_privilege('authenticated','public.business_leads','created_at','UPDATE') then
   raise exception 'Business owner must not be able to rewrite lead identity, contact, consent or creation evidence';
 end if;
 if has_column_privilege('authenticated','public.job_applications','job_id','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','applicant_id','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','cover_note','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','contact_email','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','consent_text','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','consented_at','UPDATE')
    or has_column_privilege('authenticated','public.job_applications','created_at','UPDATE') then
   raise exception 'Employer must not be able to rewrite job application identity, contact, consent or creation evidence';
 end if;
end $private_data$;
reset role;

-- Employer/business-owner status writes must not impersonate applicants or submitters.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000002',true);
do $workflow_status_guards$
declare v_message text;
begin
  begin
    update public.job_applications set status='withdrawn'
    where applicant_id='99100000-0000-0000-0000-000000000001';
    if found then raise exception 'Employer unexpectedly marked an application withdrawn'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Employers may only set reviewing, shortlisted, or rejected application states' then
      raise exception 'Application status guard failed for an unexpected reason: %',v_message;
    end if;
  end;

  update public.job_applications set status='reviewing'
  where applicant_id='99100000-0000-0000-0000-000000000001';
  if not found then raise exception 'Employer could not set a permitted application status'; end if;

  begin
    update public.business_leads set status='erasure_requested'
    where business_listing_id=(select id from public.business_directory_listings where business_name='Demo Design Studio');
    if found then raise exception 'Business owner unexpectedly set a submitter-only erasure state'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Business owners may not set submitter-only lead states' then
      raise exception 'Business-owner lead status guard failed for an unexpected reason: %',v_message;
    end if;
  end;

  update public.business_leads set status='contacted'
  where business_listing_id=(select id from public.business_directory_listings where business_name='Demo Design Studio');
  if not found then raise exception 'Business owner could not set a permitted lead status'; end if;
end
$workflow_status_guards$;
reset role;

-- Applicants may withdraw their own applications but cannot set employer workflow states.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
do $applicant_withdrawal_guard$
declare v_message text;
begin
  update public.job_applications set status='withdrawn'
  where applicant_id=auth.uid();
  if not found then raise exception 'Applicant could not withdraw their own application'; end if;

  begin
    update public.job_applications set status='withdrawn'
    where applicant_id=auth.uid();
    if found then raise exception 'Applicant unexpectedly re-applied a withdrawal transition'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Applicants may only withdraw their own applications' then
      raise exception 'Repeated applicant withdrawal guard failed for an unexpected reason: %',v_message;
    end if;
  end;

  begin
    update public.job_applications set status='reviewing'
    where applicant_id=auth.uid();
    if found then raise exception 'Applicant unexpectedly set an employer-only application state'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Applicants may only withdraw their own applications' then
      raise exception 'Applicant status guard failed for an unexpected reason: %',v_message;
    end if;
  end;
end
$applicant_withdrawal_guard$;
reset role;

-- The lead submitter may request erasure but cannot impersonate the business owner.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
do $lead_submitter_status_guard$
declare v_message text;
begin
  -- Lead owners/submitters can update only the workflow status; identity,
  -- consent and contact fields remain server-controlled and immutable to clients.
  if not has_column_privilege('authenticated','public.business_leads','status','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','submitter_id','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','business_listing_id','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','contact_name','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','contact_email','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','contact_phone','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','message','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','consent_text','UPDATE')
     or has_column_privilege('authenticated','public.business_leads','consented_at','UPDATE')
     or has_table_privilege('authenticated','public.business_leads','DELETE') then
    raise exception 'Business lead client grants must expose only status updates, never identity/contact/consent mutation or deletion';
  end if;

  if (select count(*) from public.business_leads where contact_email='customer@example.test')<>1 then
    raise exception 'Lead submitter cannot read the synthetic lead used for the erasure request';
  end if;

  begin
    update public.business_leads set status='contacted'
    where contact_email='customer@example.test';
    if found then raise exception 'Lead submitter unexpectedly marked their lead contacted'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Lead submitters may only request erasure of their own lead' then
      raise exception 'Lead submitter status guard failed for an unexpected reason: %',v_message;
    end if;
  end;

  update public.business_leads set status='erasure_requested'
  where contact_email='customer@example.test';
  if not found then raise exception 'Lead submitter could not request erasure of their own lead'; end if;
end
$lead_submitter_status_guard$;
reset role;

-- The request transition creates a private audit event without copying lead PII.
do $lead_erasure_request_audit$
declare v_lead_id uuid;
begin
  select id into v_lead_id from public.business_leads where contact_email='customer@example.test';
  if v_lead_id is null or not exists (
    select 1 from public.business_lead_erasure_events
    where business_lead_id=v_lead_id and event_type='erasure_requested'
      and actor_id='99100000-0000-0000-0000-000000000001'
  ) then
    raise exception 'Submitter erasure request was not recorded with the authenticated actor';
  end if;
  if not (select relrowsecurity from pg_class where oid='public.business_lead_erasure_events'::regclass) then
    raise exception 'Lead erasure audit table must have RLS enabled';
  end if;
  if has_table_privilege('anon','public.business_lead_erasure_events','SELECT')
     or has_table_privilege('anon','public.business_lead_erasure_events','INSERT')
     or has_table_privilege('authenticated','public.business_lead_erasure_events','SELECT')
     or has_table_privilege('authenticated','public.business_lead_erasure_events','INSERT')
     or has_table_privilege('authenticated','public.business_lead_erasure_events','UPDATE')
     or has_table_privilege('authenticated','public.business_lead_erasure_events','DELETE')
     or has_table_privilege('service_role','public.business_lead_erasure_events','SELECT')
     or has_table_privilege('service_role','public.business_lead_erasure_events','INSERT')
     or has_table_privilege('service_role','public.business_lead_erasure_events','UPDATE')
     or has_table_privilege('service_role','public.business_lead_erasure_events','DELETE') then
    raise exception 'Client/service roles must not access the private append-only lead erasure audit';
  end if;
end
$lead_erasure_request_audit$;

-- A business owner cannot forge a submitter's erasure request.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000002',true);
do $business_owner_erasure_guard$
declare v_message text;
begin
  begin
    update public.business_leads set status='erasure_requested'
    where contact_email='customer@example.test';
    if found then raise exception 'Business owner unexpectedly forged a lead erasure request'; end if;
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Business owners may not set submitter-only lead states' then
      raise exception 'Business-owner erasure guard failed for an unexpected reason: %',v_message;
    end if;
  end;

  update public.business_leads set status='closed'
    where contact_email='customer@example.test';
  if found then
    raise exception 'Business owner can still update a lead after its erasure request is pending';
  end if;

  if exists(select 1 from public.business_leads where contact_email='customer@example.test') then
    raise exception 'Business owner can still read lead PII after the submitter requested erasure';
  end if;
end
$business_owner_erasure_guard$;
reset role;

-- Only Admin may complete a pending erasure request; completion removes PII and submitter linkage.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000002',true);
do $lead_erasure_non_admin$
declare v_message text;
begin
  if has_function_privilege('anon','public.admin_complete_business_lead_erasure(uuid)','EXECUTE')
     or has_function_privilege('service_role','public.admin_complete_business_lead_erasure(uuid)','EXECUTE')
     or not has_function_privilege('authenticated','public.admin_complete_business_lead_erasure(uuid)','EXECUTE') then
    raise exception 'Admin lead erasure RPC EXECUTE ACL is not least-privilege';
  end if;
  begin
    perform public.admin_complete_business_lead_erasure((select id from public.business_leads where contact_email='customer@example.test'));
    raise exception 'Non-Admin unexpectedly completed lead erasure';
  exception when insufficient_privilege then
    get stacked diagnostics v_message=message_text;
    if v_message<>'Admin permission required' then
      raise exception 'Non-Admin lead erasure denial was unexpected: %',v_message;
    end if;
  end;
end
$lead_erasure_non_admin$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000003',true);
do $lead_erasure_admin$
declare v_id uuid;
begin
  select id into v_id from public.business_leads where contact_email='customer@example.test';
  if v_id is null then raise exception 'Pending lead erasure request was not available to Admin'; end if;
  perform public.admin_complete_business_lead_erasure(v_id);
  if not exists(
    select 1 from public.business_leads
    where id=v_id and status='erasure_completed' and submitter_id is null
      and contact_name='তথ্য মুছে ফেলা হয়েছে'
      and contact_email='deleted@redacted.invalid'
      and contact_phone is null
      and message='Lead content removed after approved erasure request.'
      and consented_at is not null
  ) then
    raise exception 'Admin lead erasure did not redact personal data while preserving non-identifying consent evidence';
  end if;
  begin
    perform public.admin_complete_business_lead_erasure(v_id);
    raise exception 'Admin unexpectedly replayed an already completed lead erasure';
  exception when others then
    if sqlerrm<>'Pending lead erasure request not found' then raise; end if;
  end;
end
$lead_erasure_admin$;
reset role;

-- The completion transition is attributed to the approving Admin; request history remains intact.
do $lead_erasure_completion_audit$
declare v_lead_id uuid;
begin
  select id into v_lead_id from public.business_leads
  where contact_email='deleted@redacted.invalid';
  if v_lead_id is null then raise exception 'Redacted lead row missing for audit verification'; end if;
  if (select count(*) from public.business_lead_erasure_events where business_lead_id=v_lead_id)<>2
     or not exists (
       select 1 from public.business_lead_erasure_events
       where business_lead_id=v_lead_id and event_type='erasure_requested'
         and actor_id='99100000-0000-0000-0000-000000000001'
     )
     or not exists (
       select 1 from public.business_lead_erasure_events
       where business_lead_id=v_lead_id and event_type='erasure_completed'
         and actor_id='99100000-0000-0000-0000-000000000003'
     ) then
    raise exception 'Lead erasure audit must preserve both submitter request and Admin completion actors';
  end if;
end
$lead_erasure_completion_audit$;

-- Defense in depth: even a privileged SQL session cannot update/delete audit rows.
do $lead_erasure_audit_immutable$
declare v_lead_id uuid;
begin
  select id into v_lead_id from public.business_leads
  where contact_email='deleted@redacted.invalid';
  begin
    update public.business_lead_erasure_events set event_type='erasure_requested'
    where business_lead_id=v_lead_id and event_type='erasure_completed';
    raise exception 'Expected append-only trigger to reject UPDATE';
  exception when insufficient_privilege then
    if sqlerrm <> 'Lead erasure audit events are append-only' then raise; end if;
  end;
  begin
    delete from public.business_lead_erasure_events
    where business_lead_id=v_lead_id and event_type='erasure_completed';
    raise exception 'Expected append-only trigger to reject DELETE';
  exception when insufficient_privilege then
    if sqlerrm <> 'Lead erasure audit events are append-only' then raise; end if;
  end;
  begin
    truncate table public.business_lead_erasure_events;
    raise exception 'Expected append-only trigger to reject TRUNCATE';
  exception when insufficient_privilege then
    if sqlerrm <> 'Lead erasure audit events are append-only' then raise; end if;
  end;
  if (select count(*) from public.business_lead_erasure_events where business_lead_id=v_lead_id)<>2 then
    raise exception 'Append-only audit mutation attempt changed retained event history';
  end if;
  if exists (
    select 1
      from pg_constraint c
      join pg_attribute a on a.attrelid=c.conrelid and a.attnum=any(c.conkey)
     where c.conrelid='public.business_lead_erasure_events'::regclass
       and c.contype='f' and a.attname='actor_id'
  ) then
    raise exception 'Audit actor attribution must not use a mutable ON DELETE foreign-key action';
  end if;
  if not (select attnotnull from pg_attribute
          where attrelid='public.business_lead_erasure_events'::regclass
            and attname='actor_id' and not attisdropped) then
    raise exception 'Every erasure audit event must retain a non-null actor UUID';
  end if;
  -- Clear the transaction-local JWT subject after earlier authenticated fixtures.
  perform set_config('request.jwt.claim.sub','',true);
  begin
    update public.business_leads set status='erasure_requested' where id=v_lead_id;
    raise exception 'Expected unauthenticated status transition to be rejected';
  exception when insufficient_privilege then
    if sqlerrm <> 'Authenticated actor required for lead erasure audit' then raise; end if;
  end;
  if not exists(select 1 from public.business_leads where id=v_lead_id and status='erasure_completed') then
    raise exception 'Unauthenticated audit attempt changed the completed lead status';
  end if;
end
$lead_erasure_audit_immutable$;

-- A different authenticated user cannot see another user's lead or job application.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000004',true);
do $isolation$
begin
 if (select count(*) from public.business_leads)<>0 then
   raise exception 'Unrelated customer can read another customer business lead';
 end if;
 if (select count(*) from public.job_applications)<>0 then
   raise exception 'Unrelated customer can read another customer job application';
 end if;
end $isolation$;
reset role;

-- A different seller must not inherit another employer's applications or another business's leads.
set local role authenticated;
select set_config('request.jwt.claim.role','authenticated',true);
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000005',true);
do $unrelated_seller_isolation$
begin
 if (select count(*) from public.business_leads)<>0 then
   raise exception 'Unrelated seller can read another business private leads';
 end if;
 if (select count(*) from public.job_applications)<>0 then
   raise exception 'Unrelated seller can read another employer private applications';
 end if;
end
$unrelated_seller_isolation$;
reset role;



-- Only the actual customer of a completed, delivered and verified service can review once.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
do $review_submit$
declare v_review uuid;
begin
 if not exists(select 1 from public.get_my_reviewable_service_items('99200000-0000-0000-0000-000000000001') where order_item_id='99200000-0000-0000-0000-000000000003') then raise exception 'Completed verified service item is not offered for review'; end if;
 v_review:=public.submit_service_review('99200000-0000-0000-0000-000000000003',5,'The completed design service was delivered as agreed.');
 if not exists(select 1 from public.service_reviews where id=v_review and reviewer_id=auth.uid() and status='pending_review') then raise exception 'Verified service review was not stored for moderation'; end if;
 begin
  perform public.submit_service_review('99200000-0000-0000-0000-000000000003',5,'Duplicate review should not be accepted');
  raise exception 'Duplicate service review was unexpectedly accepted';
 exception when unique_violation then null;
 end;
end $review_submit$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000004',true);
do $review_privacy$
begin
 if (select count(*) from public.service_reviews)<>0 then raise exception 'Unrelated customer can read pending service reviews'; end if;
 if has_function_privilege('anon','public.get_my_reviewable_service_items(uuid)','EXECUTE')
    or not has_function_privilege('authenticated','public.get_my_reviewable_service_items(uuid)','EXECUTE') then
  raise exception 'Review eligibility RPC execution ACL is not least-privilege';
 end if;
 if has_table_privilege('authenticated','public.service_reviews','INSERT') or has_table_privilege('authenticated','public.service_reviews','UPDATE') then raise exception 'Service reviews must use guarded RPCs'; end if;
 if exists(select 1 from public.get_my_reviewable_service_items('99200000-0000-0000-0000-000000000001')) then raise exception 'Unrelated customer can enumerate another customer reviewable service orders'; end if;
 begin
  perform public.submit_service_review('99200000-0000-0000-0000-000000000003',5,'Unpurchased review attempt should fail');
  raise exception 'Unrelated customer review was unexpectedly accepted';
 exception when others then if sqlerrm='Unrelated customer review was unexpectedly accepted' then raise; end if; end;
 if has_function_privilege('anon','public.submit_service_review(uuid,integer,text)','EXECUTE')
    or has_function_privilege('anon','public.review_service_rating(uuid,boolean,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.submit_service_review(uuid,integer,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.review_service_rating(uuid,boolean,text)','EXECUTE') then
  raise exception 'Service review RPC execution ACL is not least-privilege';
 end if;
 begin
  perform public.review_service_rating('99200000-0000-0000-0000-000000000099',true,null);
  raise exception 'Non-admin service review moderation was unexpectedly accepted';
 exception when others then if sqlerrm='Non-admin service review moderation was unexpectedly accepted' then raise; end if; end;
end $review_privacy$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000003',true);
do $review_admin$
declare v_review uuid;
begin
 select id into v_review from public.service_reviews where reviewer_id='99100000-0000-0000-0000-000000000001';
 perform public.review_service_rating(v_review,true,null);
 if not exists(select 1 from public.service_reviews where id=v_review and status='published' and reviewed_by=auth.uid() and reviewed_at is not null) then raise exception 'Admin service review moderation audit missing'; end if;
end $review_admin$;
reset role;

-- Marketplace abuse reports: authenticated submissions, self-report prevention, privacy and Admin resolution.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000001',true);
do $report_submit$
declare v_business uuid; v_report uuid;
begin
 select id into v_business from public.business_directory_listings where business_name='Demo Design Studio';
 v_report:=public.submit_marketplace_report('business',v_business,'misleading','The public listing details appear inaccurate.');
 if not exists(select 1 from public.marketplace_reports where id=v_report and reporter_id=auth.uid() and status='open' and reason='misleading') then raise exception 'Marketplace report was not recorded privately'; end if;
 begin
  perform public.submit_marketplace_report('business',v_business,'spam','Self-report attempt should fail');
  raise exception 'Self-report was unexpectedly accepted';
 exception when others then if sqlerrm='Self-report was unexpectedly accepted' then raise; end if; end;
end $report_submit$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000004',true);
do $report_privacy$
begin
 if (select count(*) from public.marketplace_reports)<>0 then raise exception 'Unrelated customer can read another reporter private report'; end if;
 if has_table_privilege('authenticated','public.marketplace_reports','INSERT') or has_table_privilege('authenticated','public.marketplace_reports','UPDATE') then raise exception 'Clients must submit and resolve reports only through guarded RPCs'; end if;
 if has_function_privilege('anon','public.submit_marketplace_report(text,uuid,text,text)','EXECUTE')
    or has_function_privilege('anon','public.review_marketplace_report(uuid,text,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.submit_marketplace_report(text,uuid,text,text)','EXECUTE')
    or not has_function_privilege('authenticated','public.review_marketplace_report(uuid,text,text)','EXECUTE') then
  raise exception 'Marketplace report RPC execution ACL is not least-privilege';
 end if;
 begin
  perform public.review_marketplace_report('99200000-0000-0000-0000-000000000099','dismissed','Non-admin attempt');
  raise exception 'Non-admin report moderation was unexpectedly accepted';
 exception when others then if sqlerrm='Non-admin report moderation was unexpectedly accepted' then raise; end if; end;
end $report_privacy$;
reset role;



-- Account erasure/anonymization scrubs free-text PII and unlinks report identity.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000006',true);
do $report_erasure_submit$
declare v_business uuid; v_report uuid; v_job uuid;
begin
 select id into v_business from public.business_directory_listings where business_name='Demo Design Studio';
 v_report:=public.submit_marketplace_report('business',v_business,'other','Synthetic personal details to erase: erasure@example.test');
 perform public.submit_business_lead(v_business,'Erasure Customer','erasure@example.test','01711111111',
  'Synthetic lead content containing erasure@example.test','আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।');
 select id into v_job from public.job_posts where title='Junior Graphic Designer';
 insert into public.job_applications(job_id,applicant_id,cover_note,contact_email,consent_text)
 values(v_job,'99100000-0000-0000-0000-000000000006','Synthetic application containing erasure@example.test','erasure@example.test',
  'আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।');
end $report_erasure_submit$;
reset role;
-- A display-name choice must never be interpreted as account deletion or erase user content.
update public.profiles set display_name='Deleted account' where id='99100000-0000-0000-0000-000000000006';
update public.profiles set display_name='Deleted account' where id='99100000-0000-0000-0000-000000000005';
-- Historical audit attribution must survive deletion of the actor's profile.
insert into public.business_lead_erasure_events(business_lead_id,event_type,actor_id)
values('99300000-0000-0000-0000-000000000001','erasure_requested','99100000-0000-0000-0000-000000000006');
do $no_false_erasure$
begin
 if not exists(select 1 from public.classified_listings where owner_id='99100000-0000-0000-0000-000000000005' and title='Seller test listing') then
  raise exception 'Changing display name must not trigger account erasure';
 end if;
end $no_false_erasure$;
-- Exercise the actual BEFORE DELETE trigger rather than calling the internal scrub helper directly.
delete from public.profiles where id='99100000-0000-0000-0000-000000000006';
delete from public.profiles where id='99100000-0000-0000-0000-000000000005';
do $audit_actor_retention$
begin
  if not exists (
    select 1 from public.business_lead_erasure_events
    where business_lead_id='99300000-0000-0000-0000-000000000001'
      and actor_id='99100000-0000-0000-0000-000000000006'
  ) then
    raise exception 'Deleting a profile must not rewrite immutable historical audit attribution';
  end if;
end
$audit_actor_retention$;
do $report_erasure_check$
begin
 if exists(select 1 from public.marketplace_reports where details like '%erasure@example.test%' or reporter_id='99100000-0000-0000-0000-000000000006') then
  raise exception 'Account erasure did not scrub report free text and reporter identity';
 end if;
 if exists(select 1 from public.business_leads where contact_email='erasure@example.test' or message like '%erasure@example.test%' or submitter_id='99100000-0000-0000-0000-000000000006') then
  raise exception 'Account erasure did not scrub lead contact data and submitter identity';
 end if;
 if exists(select 1 from public.job_applications where contact_email='erasure@example.test' or cover_note like '%erasure@example.test%' or applicant_id='99100000-0000-0000-0000-000000000006') then
  raise exception 'Account erasure did not scrub job application PII and applicant identity';
 end if;
 if exists(select 1 from public.classified_listings where owner_id='99100000-0000-0000-0000-000000000005' or title='Seller test listing' and status<>'archived') then raise exception 'Seller classified listing was not anonymized and archived'; end if;
 if exists(select 1 from public.business_directory_listings where owner_id='99100000-0000-0000-0000-000000000005' or business_name='Erasure Test Studio' and status<>'archived') then raise exception 'Seller business listing was not anonymized and archived'; end if;
 if exists(select 1 from public.job_posts where employer_id='99100000-0000-0000-0000-000000000005' or title='Erasure Test Job' and status<>'archived') then raise exception 'Seller job listing was not anonymized and archived'; end if;
end $report_erasure_check$;

-- Public catalog can read approved listings, but cannot write them.
set local role anon;
select set_config('request.jwt.claim.role','anon',true);
do $public_catalog$
begin
 if has_table_privilege('anon','public.service_reviews','INSERT') or has_table_privilege('anon','public.service_reviews','UPDATE') then raise exception 'Anonymous users must not write service reviews'; end if;
 if not has_column_privilege('anon','public.service_reviews','product_id','SELECT')
    or not has_column_privilege('anon','public.service_reviews','rating','SELECT')
    or not has_column_privilege('anon','public.service_reviews','status','SELECT') then
   raise exception 'Anonymous visitors are missing public-safe service review fields';
 end if;
 if has_column_privilege('anon','public.service_reviews','reviewer_id','SELECT')
    or has_column_privilege('anon','public.service_reviews','reviewed_by','SELECT')
    or has_column_privilege('anon','public.service_reviews','moderation_note','SELECT')
    or has_column_privilege('anon','public.service_reviews','id','SELECT') then
   raise exception 'Anonymous visitors can read private service review identity or moderation fields';
 end if;
 if (select count(*) from public.service_reviews where status='published')<>1 then raise exception 'Anonymous visitors cannot read published service reviews'; end if;
 if (select count(*) from public.classified_listings where status='published')<>1
    or (select count(*) from public.business_directory_listings where status='published')<>1
    or (select count(*) from public.job_posts where status='published')<>1 then
   raise exception 'Approved public listings are not visible to anonymous catalog visitors';
 end if;
 if has_table_privilege('anon','public.classified_listings','SELECT')
    or has_table_privilege('anon','public.business_directory_listings','SELECT')
    or has_table_privilege('anon','public.job_posts','SELECT') then
   raise exception 'Anonymous visitors still have table-wide SELECT on public listing tables';
 end if;
 if not has_column_privilege('anon','public.classified_listings','title','SELECT')
    or not has_column_privilege('anon','public.classified_listings','description','SELECT')
    or not has_column_privilege('anon','public.business_directory_listings','business_name','SELECT')
    or not has_column_privilege('anon','public.business_directory_listings','public_phone','SELECT')
    or not has_column_privilege('anon','public.job_posts','title','SELECT')
    or not has_column_privilege('anon','public.job_posts','description','SELECT') then
   raise exception 'Anonymous visitors are missing approved public listing display fields';
 end if;
 if has_column_privilege('anon','public.classified_listings','owner_id','SELECT')
    or has_column_privilege('anon','public.classified_listings','moderation_note','SELECT')
    or has_column_privilege('anon','public.business_directory_listings','owner_id','SELECT')
    or has_column_privilege('anon','public.business_directory_listings','moderation_note','SELECT')
    or has_column_privilege('anon','public.job_posts','employer_id','SELECT')
    or has_column_privilege('anon','public.job_posts','moderation_note','SELECT') then
   raise exception 'Anonymous visitors can read owner identities or internal moderation notes';
 end if;
 if has_table_privilege('anon','public.classified_listings','INSERT')
    or has_table_privilege('anon','public.job_posts','INSERT')
    or has_table_privilege('anon','public.business_directory_listings','INSERT') then
   raise exception 'Anonymous users must not create public marketplace listings';
 end if;
end $public_catalog$;
reset role;

-- Admin action on a report archives the reported listing and records an audit decision.
set local role authenticated;
select set_config('request.jwt.claim.sub','99100000-0000-0000-0000-000000000003',true);
do $report_admin$
declare v_report uuid;
begin
 select id into v_report from public.marketplace_reports where reason='misleading';
 if v_report is null then raise exception 'Admin cannot read marketplace report queue'; end if;
 perform public.review_marketplace_report(v_report,'actioned','Reviewed and listing archived after report.');
 if not exists(select 1 from public.marketplace_reports where id=v_report and status='actioned' and reviewed_by=auth.uid() and reviewed_at is not null) then raise exception 'Admin report resolution audit was not recorded'; end if;
 if not exists(select 1 from public.business_directory_listings where business_name='Demo Design Studio' and status='archived') then raise exception 'Actioned abuse report did not archive the reported public listing'; end if;
end $report_admin$;
reset role;

-- A verified public review is retained anonymously after its author requests account erasure.
update public.profiles set display_name='Deleted account' where id='99100000-0000-0000-0000-000000000001';
select public.phase3_anonymize_profile_content('99100000-0000-0000-0000-000000000001');
do $service_review_erasure$
begin
 if not exists(select 1 from public.service_reviews where reviewer_id is null
   and review_text='[রিভিউ মুছে ফেলা হয়েছে: অ্যাকাউন্ট erasure]' and status='published') then
  raise exception 'Service review content and reviewer identity were not anonymized on account erasure';
 end if;
end $service_review_erasure$;

rollback;
select 'Phase 3 marketplace verticals: listing moderation, lead consent, job applications, privacy and public catalog tests passed' as result;
