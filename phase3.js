(()=> {
'use strict';
const $=id=>document.getElementById(id);
const db=window.TAKIYAHUB_DB;
if(!db)return;
let currentUser=null,currentProfile=null,businesses=[],selectedServiceRequestProductId=null,serviceRequestIdempotencyKey=null,serviceRequestPayload=null;
const esc=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money=minor=>minor==null?'আলোচনা সাপেক্ষ':'৳'+(Number(minor)/100).toLocaleString('bn-BD',{minimumFractionDigits:2,maximumFractionDigits:2});
const say=(id,message)=>{const el=$(id);if(el)el.textContent=message;};
const active=()=>!!currentUser&&currentProfile?.is_active===true;
const isSeller=()=>active()&&currentProfile?.role==='seller';
const isAdmin=()=>active()&&currentProfile?.role==='admin';
const CLASSIFIED_PROMOTION_PURCHASE_ENABLED = false;
const CLASSIFIED_PAYMENT_GATEWAY_ENABLED = false;
const SERVICE_ORDER_REQUEST_ENABLED = false;
const SERVICE_PAYMENT_ENABLED = false;
const SERVICE_COMMISSION_COLLECTION_ENABLED = false;
async function context(){
 const {data:{user}}=await db.auth.getUser();currentUser=user||null;currentProfile=null;
 if(user){const {data}=await db.from('profiles').select('id,role,is_active,display_name').eq('id',user.id).maybeSingle();currentProfile=data||null;}
 renderAccess();
}
function renderAccess(){
 const sellerOnly=['businessSubmit','jobSubmit'];
 for(const id of sellerOnly){const el=$(id);if(el)el.disabled=!isSeller();}
 for(const id of ['classifiedSubmit','leadSubmit']){const el=$(id);if(el)el.disabled=!active();}
}
async function loadServices(){
 const el=$('phase3Services');if(!el)return;
 const {data,error}=await db.from('products').select('id,title,summary,category,price_minor').eq('delivery_type','service').eq('status','published').order('created_at',{ascending:false}).limit(60);
 if(error){el.textContent='সেবা লোড করা যায়নি: '+error.message;return;}
 const ids=(data||[]).map(x=>x.id);let reviewMap={};
 if(ids.length){const {data:reviews}=await db.from('service_reviews').select('product_id,rating').in('product_id',ids).eq('status','published');for(const r of reviews||[]){reviewMap[r.product_id]??={sum:0,count:0};reviewMap[r.product_id].sum+=r.rating;reviewMap[r.product_id].count++;}}
 el.innerHTML=data?.length?data.map(x=>{
  const r=reviewMap[x.id],rating=r?'রেটিং '+(r.sum/r.count).toFixed(1)+'/5 · '+r.count+'টি রিভিউ':'এখনো রিভিউ নেই';
  return '<article class="panel stack"><b>'+esc(x.title)+'</b><span class="small">'+esc(x.category)+'</span><p>'+esc(x.summary)+'</p><b>'+money(x.price_minor)+'</b><span class="small">'+rating+' · অর্ডার ও পেমেন্ট release gate পাস না করা পর্যন্ত বন্ধ।</span><button class="btn" data-service-request="'+esc(x.id)+'" data-service-title="'+esc(x.title)+'" type="button">সেবা অনুরোধ পাঠান</button><button class="btn" data-review-service="'+esc(x.id)+'" type="button">সেবা রিভিউ দিন</button><button class="btn" data-report-target="service" data-report-id="'+esc(x.id)+'" type="button">রিপোর্ট করুন</button></article>';
 }).join(''):'<div class="panel">এখনো কোনো অনুমোদিত সেবা প্রকাশিত হয়নি।</div>';
}
async function loadMyServiceRequests(){
 const mine=$('myServiceRequests'),adminPanel=$('serviceRequestAdminPanel'),adminList=$('serviceRequestAdminQueue');
 if(!mine)return;
 if(!active()){
  mine.innerHTML='<p class="small">আপনার সেবা অনুরোধ দেখতে লগইন করুন।</p>';
  if(adminPanel)adminPanel.classList.add('hidden');
  return;
 }
 const {data,error}=await db.rpc('get_my_service_requests');
 if(error){mine.textContent='সেবা অনুরোধ লোড হয়নি: '+error.message;return;}
 const labels={submitted:'নতুন অনুরোধ',quoted:'বিক্রেতার মূল্য প্রস্তাব',quote_accepted:'ক্রেতা মূল্য গ্রহণ করেছেন',quote_declined:'ক্রেতা প্রস্তাব প্রত্যাখ্যান করেছেন',declined:'বিক্রেতা অনুরোধ গ্রহণ করেননি',withdrawn:'ক্রেতা অনুরোধ প্রত্যাহার করেছেন',archived:'অ্যাকাউন্ট মুছে ফেলার কারণে সংরক্ষণ বন্ধ'};
 mine.innerHTML=data?.length?data.map(x=>{
  let actions='';
  if(currentProfile.role==='seller'&&x.status==='submitted')actions='<div class="formgrid"><label class="field">আপনার প্রস্তাবিত মূল্য (৳)<input id="serviceQuoteAmount_'+esc(x.id)+'" type="number" min="0.01" step="0.01"></label><label class="field">উত্তর<textarea id="serviceQuoteResponse_'+esc(x.id)+'" maxlength="2000" placeholder="কাজের পরিধি, সময় ও শর্ত লিখুন"></textarea></label></div><div class="row"><button class="btn primary" type="button" data-service-quote="'+esc(x.id)+'">মূল্য প্রস্তাব পাঠান</button><button class="btn" type="button" data-service-decline="'+esc(x.id)+'">অনুরোধ গ্রহণ নয়</button></div>';
  if(currentProfile.role==='customer'&&x.status==='quoted')actions='<div class="row"><button class="btn primary" type="button" data-service-decision="'+esc(x.id)+'" data-accept="true">প্রস্তাব গ্রহণ</button><button class="btn" type="button" data-service-decision="'+esc(x.id)+'" data-accept="false">প্রস্তাব প্রত্যাখ্যান</button></div>';
  if(currentProfile.role==='customer'&&['submitted','quoted'].includes(x.status))actions+='<button class="btn" type="button" data-service-withdraw="'+esc(x.id)+'">অনুরোধ প্রত্যাহার</button>';
  return '<article class="tile stack"><b>'+esc(x.product_title_snapshot)+'</b><span class="small">'+esc(labels[x.status]||x.status)+' · '+esc(new Date(x.created_at).toLocaleDateString('bn-BD'))+'</span><p>'+esc(x.request_text)+'</p><span class="small">তালিকাভুক্ত মূল্য: '+money(x.product_price_snapshot_minor)+'</span>'+(x.quoted_price_minor!=null?'<b>বিক্রেতার প্রস্তাব: '+money(x.quoted_price_minor)+'</b>':'')+(x.seller_response?'<p>'+esc(x.seller_response)+'</p>':'')+actions+'</article>';
 }).join(''):'<p class="small">এখনো কোনো সেবা অনুরোধ নেই।</p>';
 if(adminPanel){
  adminPanel.classList.toggle('hidden',!isAdmin());
  if(isAdmin()&&adminList){
   const {data:rows,error:adminError}=await db.rpc('admin_list_service_requests');
   adminList.innerHTML=adminError?'<p class="notice">Admin তালিকা লোড হয়নি: '+esc(adminError.message)+'</p>':(rows?.length?rows.map(x=>'<article class="tile stack"><b>'+esc(x.product_title_snapshot)+' · '+esc(labels[x.status]||x.status)+'</b><p>'+esc(x.request_text)+'</p><span class="small">Customer: '+esc(x.customer_id||'মুছে ফেলা')+' · Seller: '+esc(x.seller_id||'মুছে ফেলা')+'</span></article>').join(''):'<p class="small">কোনো সেবা অনুরোধ নেই।</p>');
  }
 }
}
function openServiceRequest(button){
 if(!active()||currentProfile?.role!=='customer'){say('phase3Status','সেবা অনুরোধ পাঠাতে সক্রিয় Customer অ্যাকাউন্টে লগইন করুন।');return;}
 selectedServiceRequestProductId=button.dataset.serviceRequest;
 serviceRequestIdempotencyKey=null;serviceRequestPayload=null;
 $('serviceRequestText').value='';
 $('serviceRequestProductName').textContent=button.dataset.serviceTitle||'নির্বাচিত সেবা';
 $('serviceRequestPanel').classList.remove('hidden');
 $('serviceRequestText').focus();
 $('serviceRequestPanel').scrollIntoView({behavior:'smooth',block:'center'});
}
async function submitServiceRequest(){
 if(!active()||currentProfile?.role!=='customer'||!selectedServiceRequestProductId){say('serviceRequestMsg','সক্রিয় Customer অ্যাকাউন্ট থেকে একটি সেবা নির্বাচন করুন।');return;}
 const requestText=$('serviceRequestText').value.trim();
 if(requestText.length<20||requestText.length>3000){say('serviceRequestMsg','অনুরোধের বিবরণ ২০–৩০০০ অক্ষরের মধ্যে লিখুন।');return;}
 const payload=selectedServiceRequestProductId+'|'+requestText;
 if(payload!==serviceRequestPayload){serviceRequestPayload=payload;serviceRequestIdempotencyKey=crypto.randomUUID();}
 const button=$('submitServiceRequestBtn');button.disabled=true;
 const {data,error}=await db.rpc('create_service_request',{p_product_id:selectedServiceRequestProductId,p_request_text:requestText,p_idempotency_key:serviceRequestIdempotencyKey});
 button.disabled=false;
 if(error){say('serviceRequestMsg','অনুরোধ পাঠানো যায়নি: '+error.message);return;}
 say('serviceRequestMsg','সেবা অনুরোধ পাঠানো হয়েছে। বিক্রেতার মূল্য প্রস্তাব এলে এখানে দেখা যাবে। কোনো পেমেন্ট নেওয়া হয়নি.');
 $('serviceRequestPanel').classList.add('hidden');selectedServiceRequestProductId=null;serviceRequestIdempotencyKey=null;serviceRequestPayload=null;
 await loadMyServiceRequests();
}
async function quoteServiceRequest(button){
 const id=button.dataset.serviceQuote,price=Number($('serviceQuoteAmount_'+id)?.value),minor=Math.round(price*100),response=$('serviceQuoteResponse_'+id)?.value.trim()||'';
 if(!Number.isFinite(price)||price<=0||!Number.isSafeInteger(minor)||response.length<10||response.length>2000){say('phase3Status','সঠিক মূল্য এবং কমপক্ষে ১০ অক্ষরের উত্তর দিন।');return;}
 const {error}=await db.rpc('respond_service_request',{p_request_id:id,p_quote_minor:minor,p_response:response});
 say('phase3Status',error?'মূল্য প্রস্তাব পাঠানো যায়নি: '+error.message:'মূল্য প্রস্তাব ক্রেতার কাছে পাঠানো হয়েছে।');if(!error)await loadMyServiceRequests();
}
async function declineServiceRequest(button){
 const reason=window.prompt('অনুরোধ গ্রহণ না করার কারণ (১০–১০০০ অক্ষর):');if(!reason||reason.trim().length<10)return;
 const {error}=await db.rpc('decline_service_request',{p_request_id:button.dataset.serviceDecline,p_reason:reason.trim()});
 say('phase3Status',error?'অনুরোধ প্রত্যাখ্যান হয়নি: '+error.message:'অনুরোধটি প্রত্যাখ্যান করা হয়েছে।');if(!error)await loadMyServiceRequests();
}
async function decideServiceRequest(button){
 const {error}=await db.rpc('decide_service_request',{p_request_id:button.dataset.serviceDecision,p_accept:button.dataset.accept==='true'});
 say('phase3Status',error?'সিদ্ধান্ত সংরক্ষিত হয়নি: '+error.message:(button.dataset.accept==='true'?'মূল্য প্রস্তাব গ্রহণ করা হয়েছে। পরবর্তী অর্ডার/পেমেন্ট ধাপ এখনো চালু নয়।':'মূল্য প্রস্তাব প্রত্যাখ্যান করা হয়েছে।'));if(!error)await loadMyServiceRequests();
}
async function withdrawServiceRequest(button){
 if(!window.confirm('এই সেবা অনুরোধ প্রত্যাহার করবেন?'))return;
 const {error}=await db.rpc('withdraw_service_request',{p_request_id:button.dataset.serviceWithdraw});
 say('phase3Status',error?'অনুরোধ প্রত্যাহার হয়নি: '+error.message:'সেবা অনুরোধ প্রত্যাহার করা হয়েছে।');if(!error)await loadMyServiceRequests();
}
async function loadClassifieds(){
 const el=$('classifiedCatalog');if(!el)return;
 const {data,error}=await db.from('classified_listings').select('id,title,description,category,district,price_minor,price_negotiable,created_at').eq('status','published').order('created_at',{ascending:false}).limit(60);
 if(error){el.textContent='বিজ্ঞাপন লোড হয়নি: '+error.message;return;}
 const {data:promotions}=await db.from('classified_active_promotions').select('listing_id,plan_code,plan_label_snapshot,expires_at');
 const promotionMap=new Map((promotions||[]).map(x=>[x.listing_id,x]));
 const ordered=(data||[]).slice().sort((a,b)=>Number(promotionMap.has(b.id))-Number(promotionMap.has(a.id))||new Date(b.created_at)-new Date(a.created_at));
 el.innerHTML=ordered.length?ordered.map(x=>{
  const promo=promotionMap.get(x.id);
  const badge=promo?'<span class="small"><b>'+esc(promo.plan_label_snapshot)+'</b> · মেয়াদ: '+esc(promo.expires_at)+'</span>':'';
  return '<article class="panel stack">'+badge+'<b>'+esc(x.title)+'</b><span class="small">'+esc(x.category)+' · '+esc(x.district)+'</span><p>'+esc(x.description)+'</p><b>'+money(x.price_minor)+(x.price_negotiable?' · আলোচনা সাপেক্ষ':'')+'</b><button class="btn" data-report-target="classified" data-report-id="'+esc(x.id)+'" type="button">রিপোর্ট করুন</button></article>';
 }).join(''):'<div class="panel">কোনো অনুমোদিত বিজ্ঞাপন নেই।</div>';
}
async function loadBusinesses(){
 const el=$('businessCatalog');if(!el)return;
 const {data,error}=await db.from('business_directory_listings').select('id,business_name,category,description,district,address,public_phone,public_email,website_url').eq('status','published').order('created_at',{ascending:false}).limit(100);
 if(error){el.textContent='ব্যবসার তালিকা লোড হয়নি: '+error.message;return;}
 businesses=data||[];
 el.innerHTML=businesses.length?businesses.map(x=>'<article class="panel stack"><b>'+esc(x.business_name)+'</b><span class="small">'+esc(x.category)+' · '+esc(x.district)+'</span><p>'+esc(x.description)+'</p><span class="small">'+esc(x.address||'')+'</span><span class="small">'+esc(x.public_phone||'')+' '+esc(x.public_email||'')+'</span>'+(x.website_url?'<a rel="noopener noreferrer" target="_blank" href="'+esc(x.website_url)+'">ওয়েবসাইট</a>':'')+'<button class="btn" data-report-target="business" data-report-id="'+esc(x.id)+'" type="button">রিপোর্ট করুন</button></article>').join(''):'<div class="panel">এখনো কোনো অনুমোদিত ব্যবসা তালিকাভুক্ত হয়নি।</div>';
 const select=$('leadBusiness');if(select)select.innerHTML='<option value="">ব্যবসা নির্বাচন করুন</option>'+businesses.map(x=>'<option value="'+esc(x.id)+'">'+esc(x.business_name)+'</option>').join('');
}
async function loadJobs(){
 const el=$('jobCatalog');if(!el)return;
 const {data,error}=await db.from('job_posts').select('id,title,description,employment_type,workplace,district,salary_min_minor,salary_max_minor,application_deadline').eq('status','published').order('created_at',{ascending:false}).limit(60);
 if(error){el.textContent='চাকরির তালিকা লোড হয়নি: '+error.message;return;}
 el.innerHTML=data?.length?data.map(x=>'<article class="panel stack"><b>'+esc(x.title)+'</b><span class="small">'+esc(x.employment_type)+' · '+esc(x.workplace)+' · '+esc(x.district||'')+'</span><p>'+esc(x.description)+'</p><b>'+(x.salary_min_minor==null?'বেতন আলোচনা সাপেক্ষ':money(x.salary_min_minor)+' – '+money(x.salary_max_minor))+'</b><span class="small">শেষ তারিখ: '+esc(x.application_deadline||'উল্লেখ নেই')+'</span><button class="btn primary" data-apply-job="'+esc(x.id)+'" type="button">আবেদন করুন</button><button class="btn" data-report-target="job" data-report-id="'+esc(x.id)+'" type="button">রিপোর্ট করুন</button></article>').join(''):'<div class="panel">এখনো কোনো চাকরি প্রকাশিত হয়নি।</div>';
}
async function loadLeadInbox(){
 const el=$('businessLeadInbox');if(!el)return;
 if(!isSeller()&&!isAdmin()){el.textContent='অনুমোদিত Seller অ্যাকাউন্টে লগইন করুন।';return;}
 const {data,error}=await db.from('business_leads').select('id,contact_name,contact_email,contact_phone,message,consent_text,consented_at,status,business_directory_listings!inner(owner_id,business_name)').order('created_at',{ascending:false}).limit(100);
 if(error){el.textContent='Lead inbox লোড হয়নি: '+error.message;return;}
 const own=(data||[]).filter(x=>isAdmin()||x.business_directory_listings?.owner_id===currentUser.id);
 el.innerHTML=own.length?own.map(x=>'<article class="tile stack"><b>'+esc(x.business_directory_listings.business_name)+' · '+esc(x.contact_name)+'</b><span class="small">'+esc(x.contact_email)+' '+esc(x.contact_phone||'')+'</span><p>'+esc(x.message)+'</p><span class="small">সম্মতি: '+esc(x.consented_at)+' · '+esc(x.status)+'</span><div class="row"><button class="btn" data-lead-status="'+esc(x.id)+'" data-status="contacted">যোগাযোগ হয়েছে</button><button class="btn" data-lead-status="'+esc(x.id)+'" data-status="qualified">Qualified</button><button class="btn" data-lead-status="'+esc(x.id)+'" data-status="closed">বন্ধ</button></div></article>').join(''):'এখনো কোনো Lead নেই।';
}
async function loadOwnerDashboards(){
 if(!active())return;
 const tasks=[];
 if($('myClassifieds'))tasks.push((async()=>{
  const {data,error}=await db.from('classified_listings').select('id,title,status,district').eq('owner_id',currentUser.id).order('created_at',{ascending:false}).limit(50);
  if(error){$('myClassifieds').textContent='লোড হয়নি: '+esc(error.message);return;}
  const ids=(data||[]).map(x=>x.id);
  const [promotionResult,planResult]=await Promise.all([
   ids.length?db.from('classified_active_promotions').select('listing_id,plan_label_snapshot,expires_at').in('listing_id',ids):Promise.resolve({data:[]}),
   db.from('classified_promotion_plans').select('code,label,duration_days,amount_minor,currency').eq('is_active',true).order('duration_days')
  ]);
  const promotionMap=new Map((promotionResult.data||[]).map(x=>[x.listing_id,x]));
  const plans=planResult.error?[]:(planResult.data||[]);
  $('myClassifieds').innerHTML=data?.length?data.map(x=>{
   const promo=promotionMap.get(x.id);
   const promoLabel=promo?'<span class="small">পেইড প্রচার: '+esc(promo.plan_label_snapshot)+' · '+esc(promo.expires_at)+'</span>':'<span class="small">কোনো সক্রিয় পেইড প্রচার নেই।</span>';
   const buttons=plans.length?plans.map(p=>'<button class="btn" type="button" data-promote-classified="'+esc(x.id)+'" data-plan-code="'+esc(p.code)+'" '+(!CLASSIFIED_PROMOTION_PURCHASE_ENABLED||!CLASSIFIED_PAYMENT_GATEWAY_ENABLED?'disabled':'')+'>'+esc(p.label)+' · '+money(p.amount_minor)+'</button>').join(''):'<span class="small">পেইড প্রচারের মূল্য এখনো Admin কনফিগার করেননি।</span>';
   return '<div class="tile stack"><b>'+esc(x.title)+'</b><span class="small">'+esc(x.district)+' · '+esc(x.status)+'</span>'+promoLabel+'<div class="row">'+buttons+'</div></div>';
  }).join(''):'আপনার কোনো বিজ্ঞাপন নেই।';
 })());
 if($('myBusinessListings')&&isSeller())tasks.push((async()=>{
  const {data,error}=await db.from('business_directory_listings').select('id,business_name,status,district').eq('owner_id',currentUser.id).order('created_at',{ascending:false}).limit(50);
  $('myBusinessListings').innerHTML=error?'লোড হয়নি: '+esc(error.message):(data?.length?data.map(x=>'<div class="tile"><b>'+esc(x.business_name)+'</b><span class="small">'+esc(x.district)+' · '+esc(x.status)+'</span></div>').join(''):'আপনার কোনো ব্যবসা তালিকাভুক্ত নেই।');
 })());
 if($('myJobPosts')&&isSeller())tasks.push((async()=>{
  const {data,error}=await db.from('job_posts').select('id,title,status,district').eq('employer_id',currentUser.id).order('created_at',{ascending:false}).limit(50);
  $('myJobPosts').innerHTML=error?'লোড হয়নি: '+esc(error.message):(data?.length?data.map(x=>'<div class="tile"><b>'+esc(x.title)+'</b><span class="small">'+esc(x.district||'')+' · '+esc(x.status)+'</span></div>').join(''):'আপনার কোনো চাকরির পোস্ট নেই।');
 })());
 await Promise.all(tasks);
}
async function loadEmployerApplications(){
 const el=$('employerApplications');if(!el)return;
 if(!isSeller()){el.textContent='আবেদন দেখতে Seller/Employer হিসেবে লগইন করুন।';return;}
 const {data:jobs,error:jobError}=await db.from('job_posts').select('id,title').eq('employer_id',currentUser.id);
 if(jobError){el.textContent='চাকরি লোড হয়নি: '+jobError.message;return;}
 const ids=(jobs||[]).map(x=>x.id);
 if(!ids.length){el.textContent='এখনো কোনো চাকরির আবেদন নেই।';return;}
 const {data,error}=await db.from('job_applications').select('id,job_id,cover_note,contact_email,status,consent_text,consented_at,created_at').in('job_id',ids).order('created_at',{ascending:false}).limit(100);
 if(error){el.textContent='আবেদন লোড হয়নি: '+error.message;return;}
 const titles=Object.fromEntries((jobs||[]).map(x=>[x.id,x.title]));
 el.innerHTML=data?.length?data.map(x=>'<article class="tile stack"><b>'+esc(titles[x.job_id]||'চাকরি')+' · '+esc(x.contact_email)+'</b><p>'+esc(x.cover_note)+'</p><span class="small">'+esc(x.status)+' · সম্মতি: '+esc(x.consented_at)+'</span><div class="row"><button class="btn" data-job-app-status="'+esc(x.id)+'" data-status="reviewing">পর্যালোচনায়</button><button class="btn" data-job-app-status="'+esc(x.id)+'" data-status="shortlisted">Shortlist</button><button class="btn" data-job-app-status="'+esc(x.id)+'" data-status="rejected">প্রত্যাখ্যান</button></div></article>').join(''):'এখনো কোনো চাকরির আবেদন নেই।';
}
async function loadModeration(){
 const panel=$('phase3AdminQueue'),el=$('phase3ModerationQueue');if(!panel||!el)return;
 panel.classList.toggle('hidden',!isAdmin());if(!isAdmin())return;
 const specs=[
  ['classified','classified_listings','title','district'],
  ['business','business_directory_listings','business_name','district'],
  ['job','job_posts','title','district']
 ];
 const rows=[];
 for(const [type,table,title,location] of specs){
  const {data,error}=await db.from(table).select('id,'+title+','+location+',created_at').eq('status','pending_review').order('created_at',{ascending:true}).limit(50);
  if(error){say('phase3Status','Moderation queue ত্রুটি: '+error.message);continue;}
  for(const item of data||[])rows.push({type,id:item.id,title:item[title],location:item[location]});
 }
 el.innerHTML=rows.length?rows.map(x=>'<article class="tile stack"><b>'+esc(x.type)+' · '+esc(x.title)+'</b><span class="small">'+esc(x.location||'')+'</span><div class="row"><button class="btn primary" data-review-phase3="'+esc(x.id)+'" data-type="'+esc(x.type)+'" data-approve="true">অনুমোদন</button><button class="btn" data-review-phase3="'+esc(x.id)+'" data-type="'+esc(x.type)+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'পর্যালোচনার জন্য নতুন Listing নেই।';
}


async function loadServiceReviewQueue(){
 const el=$('phase3ReviewQueue');if(!el)return;if(!isAdmin()){el.textContent='';return;}
 const {data,error}=await db.from('service_reviews').select('id,product_id,reviewer_id,rating,review_text,created_at').eq('status','pending_review').order('created_at',{ascending:true}).limit(100);
 if(error){el.textContent='রিভিউ কিউ লোড হয়নি: '+error.message;return;}
 el.innerHTML=data?.length?data.map(x=>'<article class="tile stack"><b>'+esc(x.rating)+'/5 · '+esc(x.product_id)+'</b><span class="small">Reviewer: '+esc(x.reviewer_id)+' · '+esc(x.created_at)+'</span><p>'+esc(x.review_text)+'</p><div class="row"><button class="btn primary" data-review-moderate="'+esc(x.id)+'" data-approve="true">প্রকাশ</button><button class="btn" data-review-moderate="'+esc(x.id)+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো নতুন রিভিউ নেই।';
}
async function submitServiceReview(button){
 if(!active()||currentProfile.role!=='customer'){say('phase3Status','রিভিউ দিতে সক্রিয় Customer অ্যাকাউন্টে লগইন করুন।');return;}
 const {data:eligible,error:eligibilityError}=await db.rpc('get_my_reviewable_service_items',{p_product_id:button.dataset.reviewService});
 if(eligibilityError){say('phase3Status','যোগ্য সেবা অর্ডার লোড হয়নি: '+eligibilityError.message);return;}
 if(!eligible?.length){say('phase3Status','এই সেবার কোনো সম্পন্ন ও যাচাইকৃত অর্ডার রিভিউয়ের জন্য পাওয়া যায়নি।');return;}
 const itemId=eligible.length===1?eligible[0].order_item_id:window.prompt('রিভিউয়ের জন্য সম্পন্ন সেবা নির্বাচন করুন (Order Item ID):\\n'+eligible.map(x=>x.product_title+' — '+x.order_item_id).join('\\n'));
 if(!itemId)return;
 const rating=Number(window.prompt('১ থেকে ৫-এর মধ্যে রেটিং দিন:','5'));
 if(!Number.isInteger(rating)||rating<1||rating>5){say('phase3Status','রেটিং ১–৫-এর মধ্যে হতে হবে।');return;}
 const review=window.prompt('আপনার অভিজ্ঞতা লিখুন (১০–২০০০ অক্ষর):');if(!review)return;
 const {error}=await db.rpc('submit_service_review',{p_order_item_id:itemId.trim(),p_rating:rating,p_review_text:review.trim()});
 say('phase3Status',error?'রিভিউ জমা হয়নি: '+error.message:'যাচাইকৃত সেবা রিভিউ Admin অনুমোদনের জন্য জমা হয়েছে।');
 if(!error)await loadServices();
}
async function moderateServiceReview(button){
 if(!isAdmin())return;let note=null;if(button.dataset.approve==='false'){note=window.prompt('প্রত্যাখ্যানের কারণ (কমপক্ষে ৫ অক্ষর):');if(!note||note.trim().length<5)return;}
 const {error}=await db.rpc('review_service_rating',{p_review_id:button.dataset.reviewModerate,p_approve:button.dataset.approve==='true',p_note:note});
 say('phase3Status',error?'রিভিউ moderation ব্যর্থ: '+error.message:'রিভিউ moderation সংরক্ষিত হয়েছে।');if(!error)await loadServiceReviewQueue();
}

async function loadReportQueue(){
 const el=$('phase3ReportQueue');if(!el)return;if(!isAdmin()){el.textContent='';return;}
 const {data,error}=await db.from('marketplace_reports').select('id,target_type,target_id,reporter_id,reason,details,status,created_at').in('status',['open','reviewing']).order('created_at',{ascending:true}).limit(100);
 if(error){el.textContent='রিপোর্ট কিউ লোড হয়নি: '+error.message;return;}
 el.innerHTML=data?.length?data.map(x=>'<article class="tile stack"><b>'+esc(x.target_type)+' · '+esc(x.reason)+'</b><span class="small">Target: '+esc(x.target_id)+' · Reporter: '+esc(x.reporter_id)+' · '+esc(x.created_at)+'</span><p>'+esc(x.details||'বিস্তারিত দেওয়া হয়নি')+'</p><div class="row"><button class="btn primary" data-resolve-report="'+esc(x.id)+'" data-resolution="actioned">ব্যবস্থা নেওয়া হয়েছে</button><button class="btn" data-resolve-report="'+esc(x.id)+'" data-resolution="dismissed">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো খোলা রিপোর্ট নেই।';
}
async function submitMarketplaceReport(button){
 if(!active()){say('phase3Status','রিপোর্ট করতে লগইন করুন।');return;}
 const reason=window.prompt('রিপোর্টের কারণ লিখুন: fraud, spam, prohibited, misleading, harassment, other','misleading');if(!reason)return;
 const details=window.prompt('বিস্তারিত (ঐচ্ছিক, সর্বোচ্চ ১০০০ অক্ষর):','');if(details===null)return;
 const {error}=await db.rpc('submit_marketplace_report',{p_target_type:button.dataset.reportTarget,p_target_id:button.dataset.reportId,p_reason:reason.trim().toLowerCase(),p_details:details.trim()||null});
 say('phase3Status',error?'রিপোর্ট জমা হয়নি: '+error.message:'রিপোর্ট গোপনীয়ভাবে Admin পর্যালোচনার জন্য জমা হয়েছে।');
}
async function resolveMarketplaceReport(button){
 if(!isAdmin())return;const note=window.prompt('সিদ্ধান্তের নোট (৫–৫০০ অক্ষর):');if(!note||note.trim().length<5)return;
 const {error}=await db.rpc('review_marketplace_report',{p_report_id:button.dataset.resolveReport,p_resolution:button.dataset.resolution,p_note:note.trim()});
 say('phase3Status',error?'রিপোর্টের সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'রিপোর্টের সিদ্ধান্ত ও audit সংরক্ষিত হয়েছে。');if(!error)await loadReportQueue();
}

async function loadClassifiedPromotionPlans(){
 const el=$('classifiedPromotionPlans');if(!el)return;
 const {data,error}=await db.from('classified_promotion_plans').select('code,label,duration_days,amount_minor,currency').eq('is_active',true).order('duration_days');
 if(error){el.textContent='পেইড প্রচারের পরিকল্পনা এখনো পাওয়া যাচ্ছে না।';return;}
 el.innerHTML=data?.length?data.map(x=>'<div class="tile"><b>'+esc(x.label)+'</b><span class="small">'+esc(x.duration_days)+' দিন · '+money(x.amount_minor)+'</span><span class="small">পেমেন্ট গেটওয়ে সংযুক্ত না হওয়া পর্যন্ত কেনা বন্ধ।</span></div>').join(''):'Featured ও Urgent প্রচারের মূল্য Admin নির্ধারণ করার পর এখানে দেখাবে।';
}
async function loadClassifiedPromotionAdmin(){
 const panel=$('classifiedPromotionAdmin'),list=$('classifiedPromotionAdminList');if(!panel||!list)return;
 panel.classList.toggle('hidden',!isAdmin());if(!isAdmin())return;
 const {data,error}=await db.from('classified_promotion_plans').select('code,label,duration_days,amount_minor,currency,is_active').order('code');
 if(error){list.textContent='Promotion plan কনফিগারেশন লোড হয়নি: '+error.message;return;}
 list.innerHTML=(data||[]).map(x=>'<article class="tile stack"><b>'+esc(x.code)+'</b><label class="field">নাম<input id="classifiedPlanLabel_'+esc(x.code)+'" maxlength="100" value="'+esc(x.label)+'"></label><label class="field">মেয়াদ (দিন)<input id="classifiedPlanDays_'+esc(x.code)+'" type="number" min="1" max="30" value="'+esc(x.duration_days)+'"></label><label class="field">মূল্য (৳)<input id="classifiedPlanPrice_'+esc(x.code)+'" type="number" min="0" step="0.01" value="'+(Number(x.amount_minor)/100).toFixed(2)+'"></label><label><input id="classifiedPlanActive_'+esc(x.code)+'" type="checkbox" '+(x.is_active?'checked':'')+'> পরিকল্পনা সক্রিয়</label><button class="btn" type="button" data-save-classified-plan="'+esc(x.code)+'">মূল্য সংরক্ষণ</button></article>').join('');
}
async function saveClassifiedPromotionPlan(button){
 if(!isAdmin())return;
 const code=button.dataset.saveClassifiedPlan,label=$('classifiedPlanLabel_'+code)?.value.trim(),days=Number($('classifiedPlanDays_'+code)?.value),price=Number($('classifiedPlanPrice_'+code)?.value),activePlan=$('classifiedPlanActive_'+code)?.checked===true,amountMinor=Math.round(price*100);
 if(!label||!Number.isInteger(days)||days<1||days>30||!Number.isFinite(price)||price<0||!Number.isSafeInteger(amountMinor)||(activePlan&&amountMinor<=0)){say('classifiedMsg','নাম, ১–৩০ দিনের মেয়াদ এবং সঠিক মূল্য দিন। সক্রিয় পরিকল্পনার মূল্য শূন্য হতে পারবে না।');return;}
 const {error}=await db.rpc('manage_classified_promotion_plan',{p_code:code,p_label:label,p_duration_days:days,p_amount_minor:amountMinor,p_is_active:activePlan});
 say('classifiedMsg',error?'Promotion plan সংরক্ষণ হয়নি: '+error.message:'Promotion plan-এর মূল্য ও অবস্থা সংরক্ষিত হয়েছে। কেনাকাটা এখনও বন্ধ।');
 if(!error){await loadClassifiedPromotionAdmin();await loadClassifiedPromotionPlans();await loadOwnerDashboards();}
}
async function requestClassifiedPromotion(button){
 if(!active()){say('classifiedMsg','প্রচারের অনুরোধ করতে লগইন করুন।');return;}
 if(!CLASSIFIED_PROMOTION_PURCHASE_ENABLED||!CLASSIFIED_PAYMENT_GATEWAY_ENABLED){say('classifiedMsg','Paid Featured/Urgent promotion এখনো বন্ধ; payment gateway, webhook signature verification ও আলাদা অনুমোদন বাকি।');return;}
 const {data,error}=await db.rpc('create_classified_promotion_order',{p_listing_id:button.dataset.promoteClassified,p_plan_code:button.dataset.planCode,p_idempotency_key:crypto.randomUUID()});
 say('classifiedMsg',error?'Promotion order তৈরি হয়নি: '+error.message:'Promotion order তৈরি হয়েছে; যাচাইকৃত payment provider সংযুক্ত না হওয়া পর্যন্ত সক্রিয় হবে না।');
}
async function loadServiceCommissionPolicyAdmin(){
 const panel=$('serviceCommissionAdmin');if(!panel)return;
 panel.classList.toggle('hidden',!isAdmin());if(!isAdmin())return;
 const {data,error}=await db.from('service_commission_policy').select('commission_bps,preview_enabled,collection_enabled,updated_at').eq('singleton',true).maybeSingle();
 if(error||!data){say('phase3Status','Service commission preview policy এখনো লোড হয়নি।');return;}
 $('serviceCommissionBps').value=String(data.commission_bps);
 $('serviceCommissionPreviewEnabled').checked=data.preview_enabled===true;
 $('serviceCommissionCollectionStatus').textContent=data.collection_enabled?'Collection unexpectedly enabled; release blocked.':'Collection disabled — preview only; no payment or ledger deduction.';
}
async function saveServiceCommissionPolicy(){
 if(!isAdmin())return;
 const bps=Number($('serviceCommissionBps')?.value),preview=$('serviceCommissionPreviewEnabled')?.checked===true;
 if(!Number.isInteger(bps)||bps<0||bps>5000){say('phase3Status','Commission preview rate ০–৫০০০ basis points-এর মধ্যে দিন।');return;}
 const {error}=await db.rpc('manage_service_commission_policy',{p_commission_bps:bps,p_preview_enabled:preview});
 say('phase3Status',error?'Service commission preview policy সংরক্ষণ হয়নি: '+error.message:'Service commission preview policy সংরক্ষিত; collection/payment এখনও বন্ধ।');
 if(!error)await loadServiceCommissionPolicyAdmin();
}
async function requestServiceOrder(button){
 if(!active()||currentProfile?.role!=='customer'){say('phase3Status','সেবা অর্ডার করতে সক্রিয় Customer অ্যাকাউন্ট প্রয়োজন।');return;}
 if(!SERVICE_ORDER_REQUEST_ENABLED||!SERVICE_PAYMENT_ENABLED||!SERVICE_COMMISSION_COLLECTION_ENABLED){say('phase3Status','Service order, payment এবং commission collection এখনো বন্ধ; payment/refund accounting release gate বাকি।');return;}
 const {data,error}=await db.rpc('create_order',{p_items:[{product_id:button.dataset.orderService,quantity:1}]});
 if(error){say('phase3Status','সেবা অর্ডার তৈরি হয়নি: '+error.message);return;}
 const {data:preview,error:previewError}=await db.rpc('get_service_commission_preview',{p_order_id:data});
 say('phase3Status',previewError?'অর্ডার তৈরি হয়েছে; commission preview পাওয়া যায়নি: '+previewError.message:'অর্ডার তৈরি হয়েছে; কমিশন কেবল preview, payment/collection সক্রিয় নয়। '+JSON.stringify(preview));
}
async function loadAll(){await context();await Promise.all([loadServices(),loadMyServiceRequests(),loadClassifieds(),loadClassifiedPromotionPlans(),loadClassifiedPromotionAdmin(),loadServiceCommissionPolicyAdmin(),loadBusinesses(),loadJobs(),loadLeadInbox(),loadModeration(),loadReportQueue(),loadServiceReviewQueue(),loadOwnerDashboards(),loadEmployerApplications()]);}
async function submitClassified(){
 if(!active()){say('classifiedMsg','বিজ্ঞাপন জমা দিতে লগইন করুন।');return;}
 const title=$('classifiedTitle').value.trim(),description=$('classifiedDescription').value.trim(),category=$('classifiedCategory').value.trim(),district=$('classifiedDistrict').value.trim(),price=$('classifiedPrice').value;
 const {error}=await db.from('classified_listings').insert({owner_id:currentUser.id,title,description,category,district,price_minor:price===''?null:Math.round(Number(price)*100),price_negotiable:$('classifiedNegotiable').checked,status:'pending_review'});
 say('classifiedMsg',error?'জমা হয়নি: '+error.message:'বিজ্ঞাপন Admin পর্যালোচনায় জমা হয়েছে।');if(!error){$('classifiedTitle').value='';$('classifiedDescription').value='';await loadClassifieds();}
}
async function submitBusiness(){
 if(!isSeller()){say('businessMsg','ব্যবসা জমা দিতে অনুমোদিত Seller অ্যাকাউন্ট প্রয়োজন।');return;}
 const payload={owner_id:currentUser.id,business_name:$('businessName').value.trim(),category:$('businessCategory').value.trim(),district:$('businessDistrict').value.trim(),public_phone:$('businessPhone').value.trim()||null,public_email:$('businessEmail').value.trim()||null,website_url:$('businessWebsite').value.trim()||null,address:$('businessAddress').value.trim()||null,description:$('businessDescription').value.trim(),status:'pending_review'};
 const {error}=await db.from('business_directory_listings').insert(payload);
 say('businessMsg',error?'জমা হয়নি: '+error.message:'ব্যবসার তথ্য Admin যাচাইয়ের জন্য জমা হয়েছে।');
}
async function submitJob(){
 if(!isSeller()){say('jobMsg','চাকরি পোস্ট করতে অনুমোদিত Seller/Employer অ্যাকাউন্ট প্রয়োজন।');return;}
 const min=$('jobSalaryMin').value,max=$('jobSalaryMax').value;
 const payload={employer_id:currentUser.id,title:$('jobTitle').value.trim(),description:$('jobDescription').value.trim(),district:$('jobDistrict').value.trim()||null,employment_type:$('jobType').value,workplace:$('jobWorkplace').value,salary_min_minor:min===''?null:Math.round(Number(min)*100),salary_max_minor:max===''?null:Math.round(Number(max)*100),application_deadline:$('jobDeadline').value||null,status:'pending_review'};
 const {error}=await db.from('job_posts').insert(payload);
 say('jobMsg',error?'জমা হয়নি: '+error.message:'চাকরির পোস্ট Admin পর্যালোচনায় জমা হয়েছে।');
}
async function submitLead(){
 if(!active()){say('leadMsg','Lead পাঠাতে লগইন করুন।');return;}
 if(!$('leadConsent').checked){say('leadMsg','Lead পাঠাতে সম্মতি দিতে হবে।');return;}
 const consent='আমি আমার যোগাযোগের তথ্য নির্বাচিত ব্যবসার সাথে শেয়ার করতে সম্মতি দিচ্ছি।';
 const {error}=await db.rpc('submit_business_lead',{p_business_listing_id:$('leadBusiness').value,p_contact_name:$('leadName').value.trim(),p_contact_email:$('leadEmail').value.trim(),p_contact_phone:$('leadPhone').value.trim(),p_message:$('leadMessage').value.trim(),p_consent_text:consent});
 say('leadMsg',error?'Lead পাঠানো যায়নি: '+error.message:'সম্মতিসহ Lead সফলভাবে পাঠানো হয়েছে।');
}
async function applyJob(id){
 if(!active()||currentProfile.role!=='customer'){say('phase3Status','চাকরিতে আবেদন করতে Customer অ্যাকাউন্টে লগইন করুন।');return;}
 const cover=window.prompt('আপনার আবেদন/অভিজ্ঞতা ২০–৪০০০ অক্ষরে লিখুন:');if(!cover)return;
 const email=window.prompt('যোগাযোগের ইমেইল দিন:',currentUser.email||'');if(!email)return;
 const consent=window.confirm('আপনার আবেদন ও যোগাযোগের তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছেন?');if(!consent)return;
 const consentText='আমি আমার আবেদন-সংক্রান্ত তথ্য নিয়োগদাতার সাথে শেয়ার করতে সম্মতি দিচ্ছি।';
 const {error}=await db.from('job_applications').insert({job_id:id,applicant_id:currentUser.id,cover_note:cover.trim(),contact_email:email.trim(),consent_text:consentText,status:'submitted'});
 say('phase3Status',error?'আবেদন জমা হয়নি: '+error.message:'চাকরির আবেদন জমা হয়েছে।');
}
async function updateLeadStatus(button){
 const {error}=await db.from('business_leads').update({status:button.dataset.status}).eq('id',button.dataset.leadStatus);
 say('phase3Status',error?'Lead status পরিবর্তন হয়নি: '+error.message:'Lead status আপডেট হয়েছে।');if(!error)await loadLeadInbox();
}
async function updateJobApplication(button){
 const {error}=await db.from('job_applications').update({status:button.dataset.status}).eq('id',button.dataset.jobAppStatus);
 say('phase3Status',error?'আবেদনের অবস্থা বদলায়নি: '+error.message:'আবেদনের অবস্থা আপডেট হয়েছে।');if(!error)await loadEmployerApplications();
}
async function reviewListing(button){
 if(!isAdmin())return;
 let note=null;if(button.dataset.approve==='false'){note=window.prompt('প্রত্যাখ্যানের কারণ (কমপক্ষে ৫ অক্ষর):');if(!note||note.trim().length<5)return;}
 const {error}=await db.rpc('review_phase3_listing',{p_listing_type:button.dataset.type,p_listing_id:button.dataset.reviewPhase3,p_approve:button.dataset.approve==='true',p_note:note});
 say('phase3Status',error?'পর্যালোচনা ব্যর্থ: '+error.message:'Listing সিদ্ধান্ত সংরক্ষিত হয়েছে।');if(!error)await loadModeration();
}
document.addEventListener('click',event=>{
 const serviceReview=event.target.closest('[data-review-service]');if(serviceReview){submitServiceReview(serviceReview);return;}
 const reviewModeration=event.target.closest('[data-review-moderate]');if(reviewModeration){moderateServiceReview(reviewModeration);return;}
 const report=event.target.closest('[data-report-target]');if(report){submitMarketplaceReport(report);return;}
 const resolve=event.target.closest('[data-resolve-report]');if(resolve){resolveMarketplaceReport(resolve);return;}
 const apply=event.target.closest('[data-apply-job]');if(apply){applyJob(apply.dataset.applyJob);return;}
 const lead=event.target.closest('[data-lead-status]');if(lead){updateLeadStatus(lead);return;}
 const application=event.target.closest('[data-job-app-status]');if(application){updateJobApplication(application);return;}
 const saveServiceCommission=event.target.closest('[data-save-service-commission]');if(saveServiceCommission){saveServiceCommissionPolicy();return;}
 const serviceRequest=event.target.closest('[data-service-request]');if(serviceRequest){openServiceRequest(serviceRequest);return;}
 const serviceQuote=event.target.closest('[data-service-quote]');if(serviceQuote){quoteServiceRequest(serviceQuote);return;}
 const serviceDecline=event.target.closest('[data-service-decline]');if(serviceDecline){declineServiceRequest(serviceDecline);return;}
 const serviceDecision=event.target.closest('[data-service-decision]');if(serviceDecision){decideServiceRequest(serviceDecision);return;}
 const serviceWithdraw=event.target.closest('[data-service-withdraw]');if(serviceWithdraw){withdrawServiceRequest(serviceWithdraw);return;}
 const savePlan=event.target.closest('[data-save-classified-plan]');if(savePlan){saveClassifiedPromotionPlan(savePlan);return;}
 const promote=event.target.closest('[data-promote-classified]');if(promote){requestClassifiedPromotion(promote);return;}
 const review=event.target.closest('[data-review-phase3]');if(review)reviewListing(review);
});
$('classifiedSubmit')?.addEventListener('click',submitClassified);
$('submitServiceRequestBtn')?.addEventListener('click',submitServiceRequest);
$('cancelServiceRequestBtn')?.addEventListener('click',()=>{$('serviceRequestPanel')?.classList.add('hidden');selectedServiceRequestProductId=null;serviceRequestIdempotencyKey=null;serviceRequestPayload=null;});
$('businessSubmit')?.addEventListener('click',submitBusiness);
$('jobSubmit')?.addEventListener('click',submitJob);
$('leadSubmit')?.addEventListener('click',submitLead);
for(const [inputId,containerId] of [['serviceSearch','phase3Services'],['classifiedSearch','classifiedCatalog'],['businessSearch','businessCatalog'],['jobSearch','jobCatalog']]){
 $(inputId)?.addEventListener('input',event=>{
  const query=event.target.value.trim().toLocaleLowerCase();
  $(containerId)?.querySelectorAll('article').forEach(card=>{card.hidden=!card.textContent.toLocaleLowerCase().includes(query);});
 });
}
db.auth.onAuthStateChange(()=>setTimeout(()=>loadAll().catch(e=>say('phase3Status',e.message)),0));
window.addEventListener('hashchange',()=>{if(['services','classifieds','directory','jobs','leads'].includes(location.hash.slice(1)))loadAll().catch(e=>say('phase3Status',e.message));});
loadAll().catch(e=>say('phase3Status','Phase 3 লোড হয়নি: '+e.message));
})();