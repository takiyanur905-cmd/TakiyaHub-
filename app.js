(()=> {
'use strict';
const cfg=window.TAKIYAHUB_CONFIG||{};
const $=id=>document.getElementById(id);
const say=(id,msg)=>{const el=$(id);if(el)el.textContent=msg||''};
let db=null, user=null, profile=null, recoveryMode=false, pendingSellerApplicationId=null, pendingSellerApplicationOwnerId=null;
let pendingCheckout=null;
try{pendingCheckout=JSON.parse(sessionStorage.getItem('takiyahub_pending_checkout_v1')||'null');}catch(_){pendingCheckout=null;}
let productSubmissionInFlight=false;
let sellerApplicationInFlight=false;
let accountDeletionInFlight=false;
// Refund completion only records an externally confirmed refund; keep disabled until provider and live release gates pass.
const REFUND_COMPLETION_ENABLED = false;
// Live has no refund_requests table/RPCs yet; keep every refund UI/query fail-closed.
const REFUND_REQUESTS_ENABLED = false;
// Fail closed: settlement recording stays disabled until the active database schema
// enforces two-person approval and the isolated release gate has passed.
const PAYOUT_SETTLEMENT_ENABLED = false;
// Seller upload is limited to unpublished drafts and must pass trusted byte validation.
// Buyer download/transfer remains fail-closed until entitlement and release gates pass.
const DIGITAL_FILE_UPLOAD_ENABLED = cfg.digitalFileUploadEnabled === true;
const DIGITAL_FILE_TRANSFER_ENABLED = false;
// Keep disabled until Production release approval.
const MANUAL_PAYMENT_ENABLED = cfg.manualPaymentEnabled === true &&
  cfg.manualPaymentBusinessAccountsVerified === true &&
  /^01[3-9][0-9]{8}$/.test(cfg.manualPaymentNumbers?.bkash || '') &&
  /^01[3-9][0-9]{8}$/.test(cfg.manualPaymentNumbers?.nagad || '');
const slug=s=>{const base=s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g,'').replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')||'product';return base+'-'+crypto.randomUUID().slice(0,8);};
const money=n=>new Intl.NumberFormat('bn-BD',{style:'currency',currency:'BDT',maximumFractionDigits:2}).format(n/100);
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
async function refresh(){
 $('adminPanel').classList.add('hidden');
 $('accountLifecyclePanel').classList.add('hidden');
 $('sellerQueue').replaceChildren();$('productQueue').replaceChildren();$('adminRefundQueue').replaceChildren();
 const previousUserId=user?.id||null;
 const {data:{session}}=await db.auth.getSession();user=session?.user||null;
 window.__takiyaHubAuthenticated=!!user;
 window.dispatchEvent(new CustomEvent('takiyahub:auth-state',{detail:{authenticated:!!user}}));
 window.__takiyaHubAuthState?.(!!user);
 if(previousUserId!==(user?.id||null)){pendingSellerApplicationId=null;pendingSellerApplicationOwnerId=null;}
 if(pendingCheckout&&pendingCheckout.userId!==(user?.id||null)){pendingCheckout=null;try{sessionStorage.removeItem('takiyahub_pending_checkout_v1');}catch(_){}}
 $('userBadge').textContent=user?(user.email||'সাইন ইন'):'অতিথি';
 $('logoutBtn').classList.toggle('hidden',!user);$('authPanel').classList.toggle('hidden',!!user);$('profilePanel').classList.toggle('hidden',!user);$('recoveryPanel').classList.toggle('hidden',!recoveryMode);
 profile=null;
 $('accountActivity').classList.add('hidden');
 if(user){fillCheckoutBilling();const r=await db.from('profiles').select('display_name,phone,role,is_active').eq('id',user.id).maybeSingle();if(r.error){say('authMsg','প্রোফাইল পড়া যায়নি: '+r.error.message);}else if(!r.data){say('authMsg','অ্যাকাউন্ট পাওয়া গেছে, কিন্তু প্রোফাইল তৈরি হয়নি। সহায়তা কেন্দ্রে যোগাযোগ করুন।');}else{profile=r.data;fillCheckoutBilling();$('profileText').textContent=(profile?.display_name||user.email)+' · ভূমিকা: '+(profile?.role||'customer')+' · '+(profile?.is_active?'সক্রিয়':'নিষ্ক্রিয়');$('profileDisplayName').value=profile?.display_name||'';$('profilePhone').value=profile?.phone||'';$('accountEmailStatus').textContent=user.email_confirmed_at?'ইমেইল নিশ্চিত করা হয়েছে।':'ইমেইল এখনো নিশ্চিত করা হয়নি।';$('resendConfirmationBtn').classList.toggle('hidden',!!user.email_confirmed_at);$('accountEmailInput').value=user.email||'';$('adminPanel').classList.toggle('hidden',profile?.role!=='admin'||!profile?.is_active);await loadAccountActivity();await loadAccountLifecycle();}}
 $('sellerApplicationPanel').classList.toggle('hidden',profile?.role==='seller'||profile?.role==='admin');
 $('sellerProductPanel').classList.toggle('hidden',!(profile?.role==='seller'&&profile?.is_active===true));
 const checkoutReady=MANUAL_PAYMENT_ENABLED;
 $('checkoutAvailabilityNotice').textContent=MANUAL_PAYMENT_ENABLED?'bKash/Nagad Manual Payment চালু আছে। টাকা পাঠানোর Transaction ID জমা দিন; Admin যাচাই না করা পর্যন্ত অর্ডার Paid হবে না.':'Manual Payment কোড প্রস্তুত; Production Release Gate সম্পন্ন ও অনুমোদিত না হওয়া পর্যন্ত Checkout বন্ধ থাকবে।';
 $('checkoutAvailabilityNotice')?.classList.toggle('hidden',checkoutReady);
 $('checkoutBillingFields')?.classList.toggle('hidden',!checkoutReady);
 const digitalOption=$('deliveryType')?.querySelector('option[value="digital_file"]');
 if(digitalOption)digitalOption.disabled=!DIGITAL_FILE_UPLOAD_ENABLED;
 const digitalInput=$('productFile');if(digitalInput)digitalInput.disabled=!DIGITAL_FILE_UPLOAD_ENABLED;
 if(!DIGITAL_FILE_UPLOAD_ENABLED&&$('deliveryType')?.value==='digital_file')$('deliveryType').value='service';
 await loadCatalog();if(profile?.role==='admin'&&profile.is_active){await loadQueues();await loadAdminUsers(false);}
}
async function loadAccountActivity(){
 $('accountActivity').classList.remove('hidden');
 const [applications,listings,files,orders,manualPayments]=await Promise.all([
  db.from('seller_applications').select('shop_name,status,review_note,created_at').eq('user_id',user.id).order('created_at',{ascending:false}).limit(5),
  db.from('products').select('id,title,summary,description,category,status,rejection_note,price_minor,delivery_type').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(20),
  db.from('product_files').select('product_id,original_name').eq('uploaded_by',user.id),
  db.from('orders').select('id,order_number,status,total_minor,created_at').eq('customer_id',user.id).order('created_at',{ascending:false}).limit(10),
  db.from('manual_payment_submissions').select('id,method,transaction_reference,amount_minor,status,admin_note,created_at').eq('customer_id',user.id).order('created_at',{ascending:false}).limit(10)
 ]);
 $('myManualPayments').innerHTML=manualPayments.error?'<p>পেমেন্ট রেফারেন্সের অবস্থা পড়া যায়নি: '+esc(manualPayments.error.message)+'</p>':(manualPayments.data?.length?manualPayments.data.map(x=>'<article class="tile"><b>'+esc(x.method==='bkash'?'bKash PRA/Merchant':'Nagad Merchant')+' · '+money(x.amount_minor)+'</b><p>Transaction ID: '+esc(x.transaction_reference)+' · '+esc(x.status==='submitted'?'যাচাই অপেক্ষমাণ':x.status==='verified'?'যাচাইকৃত':'প্রত্যাখ্যাত')+'</p>'+(x.admin_note?'<p>'+esc(x.admin_note)+'</p>':'')+'<p class="small">'+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p></article>').join(''):'কোনো Manual Payment রেফারেন্স জমা হয়নি।');
 $('mySellerStatus').innerHTML=applications.error?'<p>আবেদনের অবস্থা পড়া যায়নি: '+esc(applications.error.message)+'</p>':(applications.data.length?applications.data.map(x=>'<article class="tile"><b>'+esc(x.shop_name)+'</b><p>অবস্থা: '+esc(x.status)+'</p>'+(x.review_note?'<p>'+esc(x.review_note)+'</p>':'')+'</article>').join(''):'এখনো কোনো বিক্রেতা আবেদন জমা হয়নি।');
 const uploaded=new Map((files.data||[]).map(x=>[x.product_id,x.original_name]));
 if(profile?.role==='seller'){
  const [payable,payouts]=await Promise.all([db.rpc('get_seller_payable_summary'),db.from('seller_payout_requests').select('id,amount_minor,status,admin_note,transfer_reference,reviewed_at,paid_at,created_at').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(10)]);
  const payoutRows=payouts.data||[];
  let payoutEvents=[];
  let payoutEventsError=null;
  if(!payouts.error&&payoutRows.length){
   const events=await db.from('seller_payout_events').select('id,payout_request_id,old_status,new_status,transfer_reference,rejection_reason,admin_note,occurred_at').in('payout_request_id',payoutRows.map(x=>x.id)).order('occurred_at',{ascending:true});
   payoutEvents=events.data||[];payoutEventsError=events.error;
  }
  $('sellerPayable').textContent=payable.error?'পাওনার হিসাব পাওয়া যায়নি: '+esc(payable.error.message):'হিসাবে জমা পাওনা: '+money(payable.data?.find(x=>x.currency==='BDT')?.accrued_payable_minor||0)+' · এটি মোট হিসাবভুক্ত পাওনা; খোলা পেআউট অনুরোধ বাদ দিয়ে নতুন অনুরোধের সীমা সার্ভার যাচাই করবে।';
  $('sellerPayoutHistory').innerHTML=payouts.error?'<p>পেআউটের ইতিহাস পড়া যায়নি: '+esc(payouts.error.message)+'</p>':(payoutRows.length?payoutRows.map(x=>{const events=payoutEvents.filter(e=>e.payout_request_id===x.id);return '<article class="tile"><b>'+money(x.amount_minor)+'</b><p>অবস্থা: '+esc(x.status)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p>'+(x.admin_note?'<p>'+esc(x.admin_note)+'</p>':'')+(x.transfer_reference?'<p>ট্রান্সফার রেফারেন্স: '+esc(x.transfer_reference)+'</p>':'')+(x.reviewed_at?'<p>পর্যালোচনার সময়: '+esc(new Date(x.reviewed_at).toLocaleString('bn-BD'))+'</p>':'')+(x.paid_at?'<p>পরিশোধের সময়: '+esc(new Date(x.paid_at).toLocaleString('bn-BD'))+'</p>':'')+'<details><summary>পেআউটের পরিবর্তনের ইতিহাস ('+events.length+')</summary>'+(payoutEventsError?'<p>ইতিহাস লোড হয়নি: '+esc(payoutEventsError.message)+'</p>':(events.length?events.map(e=>'<p>'+esc(e.old_status||'নতুন অনুরোধ')+' → '+esc(e.new_status)+' · '+esc(new Date(e.occurred_at).toLocaleString('bn-BD'))+(e.rejection_reason?' · প্রত্যাখ্যানের কারণ: '+esc(e.rejection_reason):'')+(e.admin_note?' · নোট: '+esc(e.admin_note):'')+(e.transfer_reference?' · ট্রান্সফার রেফারেন্স: '+esc(e.transfer_reference):'')+'</p>').join(''):'<p>কোনো ইভেন্ট রেকর্ড পাওয়া যায়নি।</p>'))+'</details>'+(x.status==='requested'?'<button class="btn" data-cancel-payout="'+x.id+'">অনুরোধ বাতিল</button>':'')+'</article>';}).join(''):'এখনো কোনো পেআউট অনুরোধ নেই।');
  const sellerOrders=await db.rpc('get_seller_order_items');
  $('sellerOrders').innerHTML=sellerOrders.error?'<p>বিক্রেতার অর্ডার লোড হয়নি: '+esc(sellerOrders.error.message)+'</p>':(sellerOrders.data?.length?sellerOrders.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+'</b><p>'+esc(x.product_title)+' · '+x.quantity+' টি</p><p>আপনার পণ্যের লাইন মোট: '+money(x.line_total_minor)+'</p><p>অর্ডারের অবস্থা: '+esc(x.status)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p><p class="small muted">গ্রাহকের ব্যক্তিগত তথ্য এই বিক্রেতা ভিউতে প্রকাশ করা হয় না।</p></article>').join(''):'আপনার পণ্যের কোনো অর্ডার নেই।');
 } else {$('sellerOrders').replaceChildren();$('sellerPayable').textContent='বিক্রেতা অ্যাকাউন্টে এই হিসাব দেখা যাবে।';$('sellerPayoutHistory').replaceChildren();}

 $('myListings').innerHTML=listings.error?'<p>পণ্যের অবস্থা পড়া যায়নি: '+esc(listings.error.message)+'</p>':(listings.data.length?listings.data.map(x=>{
  const editable=['draft','rejected'].includes(x.status),digital=x.delivery_type==='digital_file';
  const fileStatus=digital?(uploaded.has(x.id)?'<p>ফাইল সংযুক্ত: '+esc(uploaded.get(x.id))+'</p>':'<p class="small">ডিজিটাল ফাইল এখনো সংযুক্ত নেই। PDF/JPEG/PNG/WEBP/MP3/MP4/TXT/CSV ফাইল যোগ করে যাচাই করুন।</p>'):'';
  const fileControls=digital&&editable?'<label class="field">ডিজিটাল ফাইল (সর্বোচ্চ ৫০ MB)<input id="file-'+esc(x.id)+'" type="file" accept=".pdf,.jpg,.jpeg,.png,.webp,.mp3,.m4a,.mp4,.txt,.csv,application/pdf,image/jpeg,image/png,image/webp,audio/mpeg,audio/mp4,video/mp4,text/plain,text/csv"></label><button class="btn" data-upload-product="'+esc(x.id)+'">ফাইল যাচাই করে জমা</button>':'';
  const editForm=editable?'<details><summary>পণ্য সম্পাদনা করে পুনরায় জমা দিন</summary><div class="formgrid"><label class="field">নাম<input id="edit-title-'+esc(x.id)+'" maxlength="160" value="'+esc(x.title)+'"></label><label class="field">ক্যাটাগরি<input id="edit-category-'+esc(x.id)+'" maxlength="100" value="'+esc(x.category)+'"></label><label class="field">মূল্য (টাকা)<input id="edit-price-'+esc(x.id)+'" type="number" min="0" step="0.01" value="'+(Number(x.price_minor)/100).toFixed(2)+'"></label><label class="field">সংক্ষিপ্ত বিবরণ<textarea id="edit-summary-'+esc(x.id)+'" maxlength="500">'+esc(x.summary)+'</textarea></label><label class="field">বিস্তারিত<textarea id="edit-description-'+esc(x.id)+'">'+esc(x.description)+'</textarea></label>'+fileControls+'</div><button class="btn primary" data-edit-product="'+esc(x.id)+'">তথ্য আপডেট ও পুনরায় জমা</button></details>':'<p class="small muted">সম্পাদনা কেবল Draft বা প্রত্যাখ্যাত পণ্যের জন্য উপলভ্য।</p>';
  return '<article class="tile"><b>'+esc(x.title)+'</b><p>অবস্থা: '+esc(x.status)+' · '+money(x.price_minor)+'</p>'+(x.status==='rejected'&&x.rejection_note?'<p>পর্যালোচনা নোট: '+esc(x.rejection_note)+'</p>':'')+fileStatus+editForm+'</article>';
 }).join(''):'এখনো কোনো পণ্য জমা হয়নি।');
 // Show itemized details for every customer order, including unpaid orders.
 // RLS restricts visible order_items to the owning customer, seller, or admin.
 let itemRows=[];
 const orderIds=(orders.data||[]).map(x=>x.id);
 if(orderIds.length){
  const q=await db.from('order_items').select('order_id,product_id,product_title_snapshot,delivery_type_snapshot,unit_price_minor,quantity,line_total_minor').in('order_id',orderIds).order('created_at',{ascending:true});
  if(!q.error)itemRows=q.data||[];
  else say('catalogMsg','অর্ডার এসেছে, তবে পণ্যের বিস্তারিত পড়া যায়নি: '+q.error.message);
 }
 const itemsByOrder=new Map();
 for(const item of itemRows){const list=itemsByOrder.get(item.order_id)||[];list.push(item);itemsByOrder.set(item.order_id,list);}
 $('myOrders').innerHTML=orders.error?'<p>অর্ডার পড়া যায়নি: '+esc(orders.error.message)+'</p>':(orders.data?.length?orders.data.map(x=>{
  const items=itemsByOrder.get(x.id)||[];
  return '<article class="tile"><b>'+esc(x.order_number)+'</b><p>অবস্থা: '+esc(x.status)+' · মোট '+money(x.total_minor)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p>'+
   (items.length?'<div class="stack">'+items.map(i=>'<div class="cart-line"><div><b>'+esc(i.product_title_snapshot)+'</b><div class="small">'+i.quantity+' টি × '+money(i.unit_price_minor)+'</div></div><div><b>'+money(i.line_total_minor)+'</b>'+(i.delivery_type_snapshot==='digital_file'&&['paid','processing','completed'].includes(x.status)?(DIGITAL_FILE_TRANSFER_ENABLED?'<button class="btn" data-download-product="'+esc(i.product_id)+'">নিরাপদে ডাউনলোড</button>':'<button class="btn" type="button" disabled aria-disabled="true">ডাউনলোড সাময়িকভাবে বন্ধ</button>'):'')+'</div></div>').join('')+'</div>':'<p class="small muted">অর্ডারের পণ্যের বিস্তারিত পাওয়া যায়নি।</p>')+
   (x.status==='pending_payment'?'<button class="btn" data-cancel-order="'+x.id+'">অপরিশোধিত অর্ডার বাতিল</button>':'<p class="small muted">পেমেন্ট/ডেলিভারি অবস্থা অর্ডারের স্ট্যাটাস অনুযায়ী পরিচালিত হবে।</p>')+'</article>';
 }).join(''):'এখনো কোনো অর্ডার নেই।');
 await loadCustomerRefunds(orders.data||[]);
}
async function loadCustomerRefunds(orders){
 const panel=$('customerRefundPanel');
 if(!panel)return;
 if(!REFUND_REQUESTS_ENABLED){panel.classList.add('hidden');return;}
 const enabled=profile?.role==='customer'&&profile?.is_active===true;
 panel.classList.toggle('hidden',!enabled);
 if(!enabled)return;
 const eligibleOrders=orders.filter(x=>['paid','processing','completed'].includes(x.status));
 const orderIds=eligibleOrders.map(x=>x.id);
 const payments=orderIds.length
  ?await db.from('payment_records').select('id,order_id,amount_minor,status,currency,created_at').in('order_id',orderIds).order('created_at',{ascending:false})
  :{data:[],error:null};
 if(payments.error){$('refundPaymentSelect').innerHTML='<option value="">পেমেন্ট লোড হয়নি</option>';say('refundMsg','পেমেন্টের তথ্য পড়া যায়নি: '+payments.error.message);return;}
 const paymentIds=(payments.data||[]).map(x=>x.id);
 const refunds=paymentIds.length
  ?await db.from('refund_requests').select('id,payment_record_id,order_id,amount_minor,status,review_class,customer_reason,review_reason,created_at').in('payment_record_id',paymentIds).order('created_at',{ascending:false})
  :{data:[],error:null};
 if(refunds.error){$('refundPaymentSelect').innerHTML='<option value="">রিফান্ডের অবস্থা লোড হয়নি</option>';say('refundMsg','রিফান্ডের তথ্য পড়া যায়নি: '+refunds.error.message);return;}
 const reserved=new Map();
 for(const r of refunds.data||[]){
  if(['requested','approved','completed'].includes(r.status))reserved.set(r.payment_record_id,(reserved.get(r.payment_record_id)||0)+Number(r.amount_minor));
 }
 const orderMap=new Map(eligibleOrders.map(x=>[x.id,x]));
 const choices=(payments.data||[]).filter(p=>p.currency==='BDT'&&['verified','partially_refunded'].includes(p.status)).map(p=>{
  const remaining=Math.max(0,Number(p.amount_minor)-(reserved.get(p.id)||0));
  return {...p,remaining,order:orderMap.get(p.order_id)};
 }).filter(p=>p.remaining>0&&p.order);
 $('refundPaymentSelect').innerHTML=choices.length
  ?choices.map(p=>'<option value="'+esc(p.id)+'" data-remaining="'+p.remaining+'">'+esc(p.order.order_number)+' · অবশিষ্ট '+money(p.remaining)+'</option>').join('')
  :'<option value="">এখন রিফান্ডযোগ্য পেমেন্ট নেই</option>';
 $('requestRefundBtn').disabled=!choices.length;
 if(!refunds.data?.length){$('myRefundRequests').innerHTML='<p class="small">এখনো কোনো রিফান্ড অনুরোধ নেই।</p>';}
 else{$('myRefundRequests').innerHTML=refunds.data.map(r=>'<article class="tile"><b>'+money(r.amount_minor)+'</b><p>অবস্থা: '+esc(r.status)+' · '+esc(r.review_class==='exception_review'?'বিশেষ পর্যালোচনা':'সাধারণ পর্যালোচনা')+'</p><p>'+esc(r.customer_reason)+'</p>'+(r.review_reason?'<p>অ্যাডমিনের নোট: '+esc(r.review_reason)+'</p>':'')+'<p class="small">'+esc(new Date(r.created_at).toLocaleString('bn-BD'))+'</p></article>').join('');}
}

const productFileUploadsInFlight=new Set();
async function removeProductFileObject(objectPath){try{const result=await db.storage.from('takiya-product-files').remove([objectPath]);return result?.error||null;}catch(error){return error;}}
async function uploadProductFile(productId,inputId='file-'+productId){
 if(!DIGITAL_FILE_UPLOAD_ENABLED){say('productMsg','ডিজিটাল ফাইল আপলোড এখনো চালু নয়।');return;}
 if(!user||profile?.role!=='seller'||!profile.is_active){say('productMsg','সক্রিয় অনুমোদিত বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 if(productFileUploadsInFlight.has(productId)){say('productMsg','এই পণ্যের ফাইল আপলোড ইতিমধ্যে চলছে; শেষ হলে আবার চেষ্টা করুন।');return;}
 productFileUploadsInFlight.add(productId);
 try{
  const input=$(inputId),file=input?.files?.[0];
  if(!file){say('productMsg','আপলোডের জন্য ফাইল নির্বাচন করুন।');return;}
  if(file.size<1||file.size>52428800){say('productMsg','ফাইলের আকার ৫০ MB-এর মধ্যে হতে হবে।');return;}
  const safeName=file.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'digital-file';
  const previous=await db.from('product_files').select('*').eq('product_id',productId).maybeSingle();
  if(previous.error){say('productMsg','আগের ফাইলের রেকর্ড যাচাই করা যায়নি; নিরাপত্তার জন্য নতুন আপলোড বন্ধ রাখা হয়েছে। '+previous.error.message);return;}
  const path=productId+'/'+crypto.randomUUID()+'-'+safeName;
  const {error:uploadError}=await db.storage.from('takiya-product-files').upload(path,file,{upsert:false,contentType:file.type||'application/octet-stream'});
  if(uploadError){say('productMsg','ফাইল আপলোড হয়নি: '+uploadError.message);return;}
  const {error:metaError}=await db.from('product_files').upsert({product_id:productId,object_path:path,original_name:file.name,mime_type:file.type||'application/octet-stream',byte_size:file.size,uploaded_by:user.id},{onConflict:'product_id'});
  if(metaError){let cleanupError=null;try{const cleanup=await db.storage.from('takiya-product-files').remove([path]);cleanupError=cleanup.error;}catch(cleanupFailure){cleanupError=cleanupFailure;}say('productMsg',cleanupError?'ফাইলের নিরাপদ রেকর্ড তৈরি হয়নি এবং অস্থায়ী ফাইল পরিষ্কার হয়নি। Admin সহায়তা প্রয়োজন। '+metaError.message:'ফাইলের নিরাপদ রেকর্ড তৈরি হয়নি: '+metaError.message);return;}
  // Keep the listing unpublished until the trusted Edge Function has inspected the stored bytes.
  const validation=await db.functions.invoke('validate-product-file',{body:{product_id:productId}});
  if(validation.error||validation.data?.validated!==true){
   const rollback=previous.data
    ?await db.from('product_files').upsert(previous.data,{onConflict:'product_id'})
    :await db.from('product_files').delete().eq('product_id',productId);
   if(rollback.error){
    say('productMsg','ফাইল যাচাই ব্যর্থ এবং আগের ফাইলের রেকর্ড পুনরুদ্ধার হয়নি। পণ্য প্রকাশ বন্ধ থাকবে; Admin সহায়তা প্রয়োজন।');
    return;
   }
   const cleanupError=await removeProductFileObject(path);
   say('productMsg',cleanupError
    ?'ফাইল যাচাই হয়নি; আগের রেকর্ড ফিরেছে, তবে নতুন আপলোড পরিষ্কার হয়নি। Admin সহায়তা প্রয়োজন।'
    :'ফাইলের সার্ভার-সাইড যাচাই হয়নি; আগের ফাইলের রেকর্ড অক্ষত রাখা হয়েছে। '+(validation.error?.message||'ফাইলের ধরন বা কনটেন্ট সমর্থিত নয়।'));
   await loadAccountActivity();
   return;
  }
  if(previous.data?.object_path){const cleanupError=await removeProductFileObject(previous.data.object_path);if(cleanupError){say('productMsg','নতুন ফাইল যাচাই হয়েছে, তবে পুরোনো ফাইল পরিষ্কার হয়নি। পণ্য Draft অবস্থায় থাকবে; Admin সহায়তা প্রয়োজন।');await loadAccountActivity();return;}}
  const submission=await db.from('products').update({status:'pending_review'}).eq('id',productId).eq('seller_id',user.id).in('status',['draft','rejected']).select('id,status').maybeSingle();
  if(submission.error||submission.data?.status!=='pending_review'){
   say('productMsg','ফাইলের সার্ভার যাচাই হয়েছে, কিন্তু পণ্যটি পর্যালোচনায় জমা হয়েছে বলে নিশ্চিত হওয়া যায়নি। '+(submission.error?.message||'পণ্যের অবস্থা ইতিমধ্যে বদলে গেছে বা অনুমতি নেই।')+' পণ্য প্রকাশ বন্ধ থাকবে।');
   await loadAccountActivity();
   return;
  }
  say('productMsg','ফাইল প্রাইভেট স্টোরেজে যুক্ত হয়েছে এবং পণ্য Admin পর্যালোচনায় জমা হয়েছে।');
  await loadAccountActivity();
 }catch(error){
  say('productMsg','ফাইল আপলোড সম্পন্ন হয়নি: '+(error?.message||'অজানা নেটওয়ার্ক/সার্ভার সমস্যা')+'। পণ্যের প্রকাশ বন্ধ রাখা হয়েছে।');
 }finally{
  productFileUploadsInFlight.delete(productId);
 }
}
async function validateExistingProductFile(productId){
 if(!DIGITAL_FILE_UPLOAD_ENABLED){say('productMsg','ডিজিটাল ফাইল যাচাই এখনো চালু নয়।');return;}
 if(!user||profile?.role!=='seller'||profile?.is_active!==true){say('productMsg','সক্রিয় অনুমোদিত বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 if(productFileUploadsInFlight.has(productId)){say('productMsg','এই পণ্যের ফাইল আপলোড বা যাচাই ইতিমধ্যে চলছে; শেষ হলে আবার চেষ্টা করুন।');return;}
 productFileUploadsInFlight.add(productId);
 try{
  const existing=await db.from('product_files')
   .select('product_id,bucket_id,object_path,uploaded_by')
   .eq('product_id',productId).eq('uploaded_by',user.id).maybeSingle();
  if(existing.error||!existing.data||existing.data.bucket_id!=='takiya-product-files'||
     !existing.data.object_path?.startsWith(productId+'/')){
   say('productMsg','নিজের পণ্যের সঠিক প্রাইভেট ফাইল রেকর্ড পাওয়া যায়নি। নতুন ফাইল আপলোড করে চেষ্টা করুন.');
   return;
  }
  const validation=await db.functions.invoke('validate-product-file',{body:{product_id:productId}});
  if(validation.error||validation.data?.validated!==true){
   say('productMsg','ডিজিটাল ফাইলের সার্ভার-সাইড যাচাই হয়নি: '+(validation.error?.message||'ফাইল যাচাই ব্যর্থ')+'। পণ্য Draft-এই থাকবে।');
   return;
  }
  const submission=await db.from('products').update({status:'pending_review'})
   .eq('id',productId).eq('seller_id',user.id).in('status',['draft','rejected'])
   .select('id,status').maybeSingle();
  if(submission.error||submission.data?.status!=='pending_review'){
   say('productMsg','ফাইল যাচাই হয়েছে, কিন্তু পণ্য Admin পর্যালোচনায় জমা হয়েছে বলে নিশ্চিত হওয়া যায়নি। পণ্য প্রকাশ বন্ধ থাকবে।');
   await loadAccountActivity();
   return;
  }
  say('productMsg','আগের ডিজিটাল ফাইল পুনরায় যাচাই হয়েছে; পণ্য Admin পর্যালোচনায় জমা হয়েছে।');
  await loadAccountActivity();
 }catch(error){
  say('productMsg','ডিজিটাল ফাইল পুনরায় যাচাই সম্পন্ন হয়নি: '+(error?.message||'অজানা নেটওয়ার্ক/সার্ভার সমস্যা')+'। পণ্য Draft-এই থাকবে।');
 }finally{
  productFileUploadsInFlight.delete(productId);
 }
}
async function downloadProductFile(productId){
 if(!DIGITAL_FILE_TRANSFER_ENABLED){say('catalogMsg','ডিজিটাল ফাইল ডাউনলোড সাময়িকভাবে বন্ধ। নিরাপত্তা ও অনুমতি যাচাই সম্পূর্ণ হলে চালু হবে।');return;}
 const {data,error}=await db.functions.invoke('download-digital-product',{body:{product_id:productId}});
 if(error||!data?.download_url||data.access_grant_recorded!==true){say('catalogMsg','ডাউনলোড অনুমতি পাওয়া যায়নি: '+(error?.message||'সার্ভার অনুমতি নিশ্চিত করেনি'));return;}
 const link=document.createElement('a');link.href=data.download_url;link.target='_blank';link.rel='noopener';link.click();link.remove();
}
async function placeOrder(productId){
 if(!user){say('authMsg','অর্ডার তৈরি করতে আগে লগইন করুন।');location.hash='#account';return;}
 if(profile?.role!=='customer'||!profile.is_active){say('catalogMsg','সক্রিয় ক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 if(cfg.portposCheckoutEnabled!==true){say('catalogMsg','PortPos merchant approval ও নিরাপদ পেমেন্ট কনফিগারেশন সম্পন্ন না হওয়া পর্যন্ত সরাসরি অর্ডার বন্ধ আছে। কোনো অর্ডার তৈরি করা হয়নি।');return;}
 const {data,error}=await db.rpc('create_order',{p_items:[{product_id:productId,quantity:1}]});
 say('catalogMsg',error?'অর্ডার তৈরি হয়নি: '+error.message:'অপরিশোধিত অর্ডার তৈরি হয়েছে। পেমেন্ট এখনো চালু হয়নি; অর্ডার নিশ্চিত নয়।');
 if(!error){await loadAccountActivity();location.hash='#account';}
}
let catalogProducts=[];
const cartProducts=new Map();
let catalogHasMore=false,catalogLoading=false;
const CATALOG_PAGE_SIZE=100;
const CART_STORAGE_KEY='takiyahub_cart_v1';
const cart=new Map();
try{const saved=JSON.parse(sessionStorage.getItem(CART_STORAGE_KEY)||'[]');if(Array.isArray(saved))for(const item of saved){if(cart.size>=20)break;if(Array.isArray(item)&&typeof item[0]==='string'&&Number.isInteger(item[1])&&item[1]>=1&&item[1]<=20)cart.set(item[0],item[1]);}}catch(_){/* optional persistence */}
function persistCart(){try{sessionStorage.setItem(CART_STORAGE_KEY,JSON.stringify([...cart.entries()]));}catch(_){/* optional persistence */}}
function checkoutCartSignature(){return JSON.stringify([...cart.entries()].sort(([a],[b])=>a.localeCompare(b)));}
function fillCheckoutBilling(){
 const values={checkoutName:profile?.display_name||'',checkoutEmail:user?.email||'',checkoutPhone:profile?.phone||''};
 for(const [id,value] of Object.entries(values)){const el=$(id);if(el&&!el.value.trim()&&value)el.value=value;}
}
function readCheckoutBilling(){
 const billing={name:$('checkoutName').value.trim(),email:$('checkoutEmail').value.trim(),phone:$('checkoutPhone').value.trim(),address:{street:$('checkoutStreet').value.trim(),city:$('checkoutCity').value.trim(),state:$('checkoutState').value.trim(),zipcode:$('checkoutZipcode').value.trim(),country:'BD'}};
 if(billing.name.length<2||billing.name.length>50||billing.email.length<3||billing.email.length>50||! /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(billing.email)||!/^\+?[0-9]{9,15}$/.test(billing.phone)||billing.address.street.length<2||billing.address.street.length>200||billing.address.city.length<2||billing.address.city.length>200||billing.address.state.length<2||billing.address.state.length>50||billing.address.zipcode.length<3||billing.address.zipcode.length>8)throw new Error('PortPos-এর জন্য নাম, ইমেইল, ফোন ও সম্পূর্ণ বিলিং ঠিকানা দিন।');
 return billing;
}
function renderCart(){
 const host=$('cartItems');let total=0,quantity=0;
 const rows=[...cart.entries()].map(([id,count])=>({product:catalogProducts.find(p=>p.id===id)||cartProducts.get(id),count})).filter(x=>x.product);
 if(!rows.length)host.innerHTML='<p class="small muted">এখনো Cart-এ কোনো পণ্য নেই।</p>';
 else host.innerHTML=rows.map(({product,count})=>{const line=Number(product.price_minor)*count;total+=line;quantity+=count;return '<article class="cart-line"><div><div class="cart-line-title">'+esc(product.title)+'</div><div class="cart-line-price">'+money(product.price_minor)+' × '+count+' = '+money(line)+'</div></div><div class="cart-controls"><button class="btn" type="button" data-cart-dec="'+esc(product.id)+'" aria-label="একটি কমান">−</button><b>'+count+'</b><button class="btn" type="button" data-cart-inc="'+esc(product.id)+'" aria-label="একটি বাড়ান">+</button><button class="btn" type="button" data-cart-remove="'+esc(product.id)+'">বাদ</button></div></article>';}).join('');
 const checkoutReady=cfg.portposCheckoutEnabled===true;
 $('cartTotal').textContent=money(total);$('checkoutBtn').disabled=!rows.length||!checkoutReady;$('clearCartBtn').disabled=!rows.length;
 $('checkoutBtn').textContent=!checkoutReady?'পেমেন্ট ব্যবস্থা প্রস্তুত নয়':(quantity?'অর্ডার তৈরি করুন ('+quantity+'টি)':'অর্ডার তৈরি করুন');
 persistCart();
}
let selectedDialogProductId=null;
function openProductDetails(productId){
 const p=catalogProducts.find(x=>x.id===productId);if(!p)return;
 selectedDialogProductId=productId;
 $('dialogProductTitle').textContent=p.title;
 $('dialogProductCategory').textContent=(p.category||'অন্যান্য')+' · '+(p.delivery_type==='service'?'সেবা':'ডিজিটাল পণ্য');
 $('dialogProductDescription').textContent=p.description||p.summary||'বিস্তারিত বিবরণ দেওয়া হয়নি।';
 $('dialogProductPrice').textContent=money(p.price_minor);
 $('productDialog').showModal();
}
function addToCart(productId){const p=catalogProducts.find(x=>x.id===productId);if(!p)return;if(!cart.has(productId)&&cart.size>=20){say('cartMsg','একটি অর্ডারে সর্বোচ্চ ২০ ধরনের পণ্য রাখা যাবে। আগে Cart থেকে কোনো পণ্য বাদ দিন।');return;}cart.set(productId,Math.min(20,(cart.get(productId)||0)+1));renderCart();say('cartMsg',p.title+' Cart-এ যোগ হয়েছে।');}
async function checkoutCart(){
 if(!user){say('cartMsg','অর্ডার তৈরি করতে আগে লগইন করুন।');location.hash='#account';return;}
 if(profile?.role!=='customer'||profile?.is_active!==true){say('cartMsg','সক্রিয় ক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const items=[...cart.entries()].map(([product_id,quantity])=>({product_id,quantity}));
 if(!items.length)return;
 if(items.length>20){say('cartMsg','একটি অর্ডারে সর্বোচ্চ ২০ ধরনের পণ্য রাখা যাবে।');return;}
 const signature=checkoutCartSignature();
 if(pendingCheckout?.orderId&&pendingCheckout.userId!==user.id){pendingCheckout=null;try{sessionStorage.removeItem('takiyahub_pending_checkout_v1');}catch(_){}}
 if(pendingCheckout?.orderId&&pendingCheckout.signature!==signature){say('cartMsg','আগের অপরিশোধিত অর্ডার বাতিল না করে নতুন Cart দিয়ে অর্ডার করা যাবে না।');return;}
 if(MANUAL_PAYMENT_ENABLED){
  $('checkoutBtn').disabled=true;
  try{
   let orderId=pendingCheckout?.orderId||null;
   if(!orderId){const created=await db.rpc('create_order',{p_items:items});if(created.error||!created.data)throw new Error(created.error?.message||'অর্ডার তৈরি হয়নি');orderId=created.data;pendingCheckout={orderId,signature,userId:user.id};try{sessionStorage.setItem('takiyahub_pending_checkout_v1',JSON.stringify(pendingCheckout));}catch(_){}}
   const order=await db.from('orders').select('order_number,total_minor,status').eq('id',orderId).eq('customer_id',user.id).maybeSingle();
   if(order.error||!order.data||order.data.status!=='pending_payment')throw new Error('অর্ডারের অবস্থা যাচাই করা যায়নি');
   $('manualPaymentOrderNumber').textContent=order.data.order_number;$('manualPaymentAmount').textContent=money(order.data.total_minor);
   $('manualPaymentFields').classList.remove('hidden');updateManualPaymentReceiver();
   say('cartMsg','অর্ডার তৈরি হয়েছে। নিচের নম্বরে সঠিক পরিমাণ Send Money করে Transaction ID জমা দিন। Admin নিজের bKash/Nagad হিসাব মিলিয়ে তারপরই Paid করবেন।');
  }catch(error){say('cartMsg','অর্ডার তৈরি/যাচাই হয়নি: '+error.message);}
  finally{$('checkoutBtn').disabled=false;}
  return;
 }
 if(cfg.portposCheckoutEnabled===true){
  let billing;try{billing=readCheckoutBilling();}catch(e){say('cartMsg',e.message);return;}
  $('checkoutBtn').disabled=true;say('cartMsg','নিরাপদ পেমেন্ট ইনভয়েস তৈরি হচ্ছে…');
  let orderId=pendingCheckout?.orderId||null;
  if(!orderId){const created=await db.rpc('create_order',{p_items:items});if(created.error||!created.data){say('cartMsg','অর্ডার তৈরি হয়নি: '+(created.error?.message||'অর্ডার আইডি পাওয়া যায়নি'));$('checkoutBtn').disabled=false;return;}orderId=created.data;pendingCheckout={orderId,signature,userId:user.id};try{sessionStorage.setItem('takiyahub_pending_checkout_v1',JSON.stringify(pendingCheckout));}catch(_){}}
  const {data,error}=await db.functions.invoke('portpos-payment',{body:{order_id:orderId,billing}});
  if(error||!data?.checkout_url){say('cartMsg','অর্ডার তৈরি হয়েছে, কিন্তু পেমেন্ট লিংক তৈরি হয়নি। একই Cart রেখে আবার চেষ্টা করুন। '+(error?.message||data?.error||''));$('checkoutBtn').disabled=false;await loadAccountActivity();return;}
  cart.clear();pendingCheckout=null;try{sessionStorage.removeItem('takiyahub_pending_checkout_v1');}catch(_){}renderCart();say('cartMsg','পেমেন্ট পেজে নেওয়া হচ্ছে…');window.location.assign(data.checkout_url);return;
 }
 say('cartMsg','Manual Payment Release Gate সম্পন্ন ও অনুমোদিত না হওয়া পর্যন্ত Checkout বন্ধ আছে। কোনো অর্ডার তৈরি হয়নি।');
}
function updateManualPaymentReceiver(){
 const method=$('manualPaymentMethod')?.value||'bkash';
 const receiver=method==='nagad'?cfg.manualPaymentNumbers?.nagad:cfg.manualPaymentNumbers?.bkash;
 $('manualPaymentReceiver').textContent=receiver||'পেমেন্ট নম্বর কনফিগার করা হয়নি';
 $('manualPaymentMethodLabel').textContent=method==='nagad'?'Nagad Merchant':'bKash PRA/Merchant';
}
async function submitManualPayment(){
 if(!MANUAL_PAYMENT_ENABLED||!user||profile?.role!=='customer'||profile?.is_active!==true||!pendingCheckout?.orderId){say('cartMsg','Manual Payment সক্রিয় নয় অথবা অর্ডার যাচাই করা যাচ্ছে না।');return;}
 const method=$('manualPaymentMethod').value,senderPhone=$('manualPaymentSenderPhone').value.trim(),reference=$('manualPaymentReference').value.trim().toUpperCase();
 if(!/^01[3-9][0-9]{8}$/.test(senderPhone)){say('cartMsg','প্রেরকের ১১ সংখ্যার বাংলাদেশি মোবাইল নম্বর দিন।');return;}
 if(!/^[A-Z0-9-]{4,80}$/.test(reference)){say('cartMsg','Transaction ID ৪–৮০ অক্ষরের সঠিকভাবে লিখুন।');return;}
 const order=await db.from('orders').select('total_minor,status').eq('id',pendingCheckout.orderId).eq('customer_id',user.id).maybeSingle();
 if(order.error||!order.data||order.data.status!=='pending_payment'){say('cartMsg','অর্ডারটি যাচাই করা যায়নি বা আর পেমেন্টের অপেক্ষায় নেই।');return;}
 $('submitManualPaymentBtn').disabled=true;
 const {error}=await db.rpc('submit_manual_payment',{p_order_id:pendingCheckout.orderId,p_method:method,p_sender_phone:senderPhone,p_transaction_reference:reference,p_amount_minor:order.data.total_minor});
 if(error){say('cartMsg','পেমেন্ট রেফারেন্স জমা হয়নি: '+error.message);$('submitManualPaymentBtn').disabled=false;return;}
 cart.clear();pendingCheckout=null;try{sessionStorage.removeItem('takiyahub_pending_checkout_v1');}catch(_){}renderCart();$('manualPaymentFields').classList.add('hidden');$('manualPaymentSenderPhone').value='';$('manualPaymentReference').value='';
 say('cartMsg','পেমেন্ট রেফারেন্স জমা হয়েছে। অর্ডার এখনো অপরিশোধিত থাকবে; Admin নিজের bKash/Nagad হিসাবের Transaction ID ও পরিমাণ মিলিয়ে অনুমোদন করলেই Paid হবে।');await loadAccountActivity();
}
function renderCatalog(){
 const host=$('catalog');
 const term=($('catalogSearch')?.value||'').trim().toLocaleLowerCase('bn-BD');
 const category=$('catalogCategory')?.value||'';
 const sort=$('catalogSort')?.value||'newest';
 let rows=catalogProducts.filter(p=>{
  const haystack=[p.title,p.summary,p.description,p.category].join(' ').toLocaleLowerCase('bn-BD');
  return (!term||haystack.includes(term))&&(!category||p.category===category);
 });
 if(sort==='price-low')rows.sort((a,b)=>Number(a.price_minor)-Number(b.price_minor));
 else if(sort==='price-high')rows.sort((a,b)=>Number(b.price_minor)-Number(a.price_minor));
 else if(sort==='name')rows.sort((a,b)=>String(a.title).localeCompare(String(b.title),'bn'));
 else rows.sort((a,b)=>new Date(b.published_at||0)-new Date(a.published_at||0));
 $('catalogCount').textContent=rows.length+'টি পণ্য পাওয়া গেছে · '+catalogProducts.length+'টি লোড করা হয়েছে';
 $('catalogMoreBtn')?.classList.toggle('hidden',!catalogHasMore);
 if(!rows.length){host.innerHTML='<div class="tile muted">এই অনুসন্ধান বা ক্যাটাগরিতে কোনো প্রকাশিত পণ্য পাওয়া যায়নি। ফিল্টার পরিবর্তন করে দেখুন।</div>';return;}
 host.innerHTML=rows.map(p=>'<article class="tile product"><span class="small">'+esc(p.category||'অন্যান্য')+'</span><h3>'+esc(p.title)+'</h3><p class="muted">'+esc(p.summary)+'</p><div class="price">'+money(p.price_minor)+'</div><span class="small">'+(p.delivery_type==='service'?'সেবা':'ডিজিটাল পণ্য')+'</span><div class="row"><button class="btn" data-product-details="'+esc(p.id)+'">বিস্তারিত</button><button class="btn primary" data-cart-add="'+esc(p.id)+'">Cart-এ যোগ করুন</button></div></article>').join('');
}
async function loadCatalog(){
 const host=$('catalog');
 const {data,error}=await db.from('products').select('id,title,summary,description,category,price_minor,currency,delivery_type,published_at').eq('status','published').order('published_at',{ascending:false}).range(0,CATALOG_PAGE_SIZE-1);
 if(error){host.innerHTML='<div class="tile">ক্যাটালগ লোড হয়নি। ডেটাবেস migration ও RLS যাচাই করুন।</div>';say('catalogMsg',error.message);$('catalogCount').textContent='ক্যাটালগ লোড করা যায়নি';return;}
 catalogProducts=data||[];catalogHasMore=catalogProducts.length===CATALOG_PAGE_SIZE;
 const loadedIds=new Set(catalogProducts.map(p=>p.id));
 const missingCartIds=[...cart.keys()].filter(id=>!loadedIds.has(id));
 if(missingCartIds.length){
  const savedProducts=await db.from('products').select('id,title,summary,description,category,price_minor,currency,delivery_type,published_at').in('id',missingCartIds).eq('status','published');
  if(savedProducts.error){say('cartMsg','সংরক্ষিত Cart-এর কিছু পণ্য যাচাই করা যায়নি। আবার পৃষ্ঠা লোড করুন।');}
  else{
   const available=new Set((savedProducts.data||[]).map(p=>p.id));
   for(const id of missingCartIds){if(!available.has(id))cart.delete(id);}
   for(const p of savedProducts.data||[])cartProducts.set(p.id,p);
  }
 }
 renderCart();
 const categories=[...new Set(catalogProducts.map(p=>(p.category||'').trim()).filter(Boolean))].sort((a,b)=>a.localeCompare(b,'bn'));
 $('catalogCategory').innerHTML='<option value="">সব ক্যাটাগরি</option>'+categories.map(c=>'<option value="'+esc(c)+'">'+esc(c)+'</option>').join('');
 renderCatalog();
}
async function loadMoreCatalog(){
 if(catalogLoading||!catalogHasMore)return;
 catalogLoading=true;const button=$('catalogMoreBtn');button.disabled=true;button.textContent='লোড হচ্ছে…';
 const from=catalogProducts.length,selectedCategory=$('catalogCategory').value;
 const {data,error}=await db.from('products').select('id,title,summary,description,category,price_minor,currency,delivery_type,published_at').eq('status','published').order('published_at',{ascending:false}).range(from,from+CATALOG_PAGE_SIZE-1);
 catalogLoading=false;button.disabled=false;button.textContent='আরও পণ্য দেখুন';
 if(error){say('catalogMsg','আরও পণ্য লোড হয়নি: '+error.message);return;}
 const seen=new Set(catalogProducts.map(p=>p.id));
 catalogProducts.push(...(data||[]).filter(p=>!seen.has(p.id)));
 catalogHasMore=(data||[]).length===CATALOG_PAGE_SIZE;
 const categories=[...new Set(catalogProducts.map(p=>(p.category||'').trim()).filter(Boolean))].sort((a,b)=>a.localeCompare(b,'bn'));
 $('catalogCategory').innerHTML='<option value="">সব ক্যাটাগরি</option>'+categories.map(x=>'<option value="'+esc(x)+'">'+esc(x)+'</option>').join('');
 $('catalogCategory').value=selectedCategory;
 renderCatalog();

}

async function saveProfile(){
 if(!user||!profile){say('profileMsg','প্রোফাইল সম্পাদনার জন্য লগইন করুন।');return;}
 const displayName=$('profileDisplayName').value.trim(),phone=$('profilePhone').value.trim();
 if(displayName.length<2||displayName.length>100||phone.length>30){say('profileMsg','নাম ২–১০০ অক্ষরের এবং ফোন নম্বর সর্বোচ্চ ৩০ অক্ষরের দিন।');return;}
 const {data,error}=await db.from('profiles').update({display_name:displayName,phone:phone||null}).eq('id',user.id).select('id').maybeSingle();
 if(error||!data){say('profileMsg','প্রোফাইল সংরক্ষণ হয়নি: '+(error?.message||'আপনার অ্যাকাউন্টে পরিবর্তনের অনুমতি নেই বা প্রোফাইল পাওয়া যায়নি।'));return;}
 say('profileMsg','প্রোফাইল সংরক্ষিত হয়েছে।');
 profile.display_name=displayName;profile.phone=phone||null;$('profileText').textContent=displayName+' · ভূমিকা: '+(profile.role||'customer')+' · '+(profile.is_active?'সক্রিয়':'নিষ্ক্রিয়');
}
async function completePasswordRecovery(){
 const password=$('newPassword').value;
 if(password.length<8){say('recoveryMsg','নতুন পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।');return;}
 const {error}=await db.auth.updateUser({password});
 say('recoveryMsg',error?'পাসওয়ার্ড পরিবর্তন হয়নি: '+error.message:'পাসওয়ার্ড সফলভাবে পরিবর্তিত হয়েছে। এখন নতুন পাসওয়ার্ড দিয়ে লগইন করতে পারবেন।');
 if(!error){recoveryMode=false;$('recoveryPanel').classList.add('hidden');$('newPassword').value='';}
}
async function auth(action){
 const email=$('authEmail').value.trim(),password=$('authPassword').value,name='';
 if(!email||!$('authEmail').validity.valid){say('authMsg','সঠিক ইমেইল ঠিকানা লিখুন।');return;}
 if(action==='signup'&&name.length<2){say('authMsg','নতুন অ্যাকাউন্টের জন্য নাম কমপক্ষে ২ অক্ষরের দিন।');return;}
 if((action==='signup'||action==='login')&&password.length<8){say('authMsg','পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।');return;}
 try{
  let r;
  if(action==='signup')r=await db.auth.signUp({email,password,options:{emailRedirectTo:location.origin+location.pathname,data:{display_name:name}}});
  if(action==='login')r=await db.auth.signInWithPassword({email,password});
  if(action==='reset')r=await db.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname});
  if(r.error){say('authMsg','সমস্যা: '+r.error.message);return;}
  say('authMsg',action==='reset'?'ইমেইল ঠিক থাকলে পাসওয়ার্ড রিসেট লিংক পাঠানো হবে।':action==='signup'?(r.data?.session?'অ্যাকাউন্ট তৈরি হয়েছে এবং সেশন চালু হয়েছে।':'অ্যাকাউন্টের অনুরোধ গ্রহণ করা হয়েছে। Inbox ও Spam ফোল্ডার দেখে ইমেইল নিশ্চিত করুন।'):'লগইন সফল হয়েছে।');
  await refresh();
 }catch(error){say('authMsg','অনুরোধ সম্পন্ন হয়নি। ইন্টারনেট সংযোগ পরীক্ষা করে আবার চেষ্টা করুন।');}
}
async function resendConfirmation(){
 const email=user?.email||$('authEmail').value.trim();
 if(!email){say('authMsg','যে ইমেইল নিশ্চিত করতে চান সেটি লিখুন।');return;}
 const {error}=await db.auth.resend({type:'signup',email,options:{emailRedirectTo:location.origin+location.pathname}});
 say('authMsg',error?'নিশ্চিতকরণ ইমেইল পাঠানো যায়নি: '+error.message:'নিশ্চিতকরণ ইমেইল পুনরায় পাঠানোর অনুরোধ হয়েছে। Inbox ও Spam ফোল্ডার দেখুন।');
}
async function requestEmailChange(){
 const email=$('accountEmailInput').value.trim();
 if(!email||!$('accountEmailInput').validity.valid){say('accountEmailMsg','সঠিক নতুন ইমেইল ঠিকানা লিখুন।');return;}
 if(email.toLowerCase()===String(user?.email||'').toLowerCase()){say('accountEmailMsg','নতুন ইমেইলটি বর্তমান ইমেইলের মতোই।');return;}
 const {error}=await db.auth.updateUser({email},{emailRedirectTo:location.origin+location.pathname});
 say('accountEmailMsg',error?'ইমেইল পরিবর্তনের অনুরোধ হয়নি: '+error.message:'নতুন ইমেইল ঠিকানায় নিশ্চিতকরণ লিংক পাঠানোর অনুরোধ হয়েছে। নিশ্চিত না হওয়া পর্যন্ত বর্তমান ইমেইলই কার্যকর থাকবে।');
}
async function applySeller(){
 if(sellerApplicationInFlight){say('sellerMsg','আগের আবেদন জমার অনুরোধ চলছে। অনুগ্রহ করে অপেক্ষা করুন।');return;}
 if(!user){say('sellerMsg','আগে লগইন করুন।');return;}
 const file=$('sellerPrimaryDoc')?.files?.[0];
 if(!file){say('sellerMsg','প্রযোজ্য ব্যবসায়িক কাগজপত্রের স্ক্যান/ছবি নির্বাচন করুন।');return;}
 const allowed=['application/pdf','image/jpeg','image/png'];
 if(!allowed.includes(file.type)||file.size<1||file.size>10485760){say('sellerMsg','শুধু PDF, JPG বা PNG ফাইল; সর্বোচ্চ ১০ MB।');return;}
 let identifierType=$('sellerIdentifierType').value;
 const identifierNumber=$('sellerIdentifierNumber').value.trim();
 const legalName=$('legalName').value.trim(),shopName=$('shopName').value.trim(),sellerDescription=$('sellerDesc').value.trim(),contactPhone=$('sellerPhone').value.trim();
 const extraFiles=Array.from($('sellerExtraDocs')?.files||[]);
 const extraBytes=extraFiles.reduce((sum,item)=>sum+item.size,0);
 if(legalName.length<3||shopName.length<2||sellerDescription.length<20||contactPhone.length<7||identifierNumber.length<3){say('sellerMsg','আইনগত নাম, দোকানের নাম, কমপক্ষে ২০ অক্ষরের বিবরণ, সঠিক ফোন ও পরিচয়পত্র নম্বর দিন।');return;}
 if(extraFiles.length>5||extraBytes>52428800||extraFiles.some(item=>!allowed.includes(item.type)||item.size<1||item.size>10485760)){say('sellerMsg','সর্বোচ্চ ৫টি অতিরিক্ত PDF/JPG/PNG ফাইল দিন; প্রতিটি ১০ MB এবং মোট ৫০ MB-এর মধ্যে হতে হবে।');return;}
 const button=$('applySellerBtn');
 sellerApplicationInFlight=true;
 if(button)button.disabled=true;
 try{
  let applicationId=pendingSellerApplicationOwnerId===user.id?pendingSellerApplicationId:null;
  if(!applicationId){
   const existing=await db.from('seller_applications').select('id,business_identifier_type').eq('user_id',user.id).eq('status','pending').order('created_at',{ascending:false}).limit(1).maybeSingle();
   if(existing.error){say('sellerMsg','আগের আবেদন যাচাই করা যায়নি: '+existing.error.message);return;}
   applicationId=existing.data?.id||null;
   if(applicationId){pendingSellerApplicationId=applicationId;pendingSellerApplicationOwnerId=user.id;}
   if(existing.data?.business_identifier_type)identifierType=existing.data.business_identifier_type;
  }
  if(!applicationId&&!identifierNumber){say('sellerMsg','ব্যবসার নিবন্ধন/পরিচয়পত্র নম্বর লিখুন।');return;}
  if(!applicationId){
   const args={p_legal_name:legalName,p_shop_name:shopName,p_description:sellerDescription,p_contact_phone:contactPhone,p_business_identifier_type:identifierType,p_business_identifier_number:identifierNumber};
   const created=await db.rpc('apply_as_seller',args);
   if(created.error){say('sellerMsg','আবেদন তৈরি হয়নি: '+created.error.message);return;}
   applicationId=created.data;pendingSellerApplicationId=applicationId;pendingSellerApplicationOwnerId=user.id;
  }
  const safeName=file.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'business-document';
  const path=user.id+'/'+applicationId+'/'+crypto.randomUUID()+'-'+safeName;
  say('sellerMsg','আবেদন তৈরি হয়েছে। গোপনীয় স্টোরেজে কাগজপত্র আপলোড হচ্ছে…');
  const uploaded=await db.storage.from('seller-application-documents').upload(path,file,{upsert:false,contentType:file.type});
  if(uploaded.error){say('sellerMsg','আবেদন সংরক্ষিত আছে, কিন্তু ফাইল আপলোড হয়নি: '+uploaded.error.message+'। একই আবেদন আবার চেষ্টা করতে পারবেন।');return;}
  const meta=await db.from('seller_application_documents').insert({application_id:applicationId,user_id:user.id,document_type:identifierType,object_path:path,original_name:file.name,mime_type:file.type,byte_size:file.size});
  if(meta.error){const cleanup=await db.storage.from('seller-application-documents').remove([path]);say('sellerMsg','ফাইলের যাচাইযোগ্য রেকর্ড তৈরি হয়নি: '+meta.error.message+(cleanup.error?'। অস্থায়ী ফাইল পরিষ্কার করা যায়নি; Admin পর্যালোচনা প্রয়োজন।':'। একই আবেদন আবার চেষ্টা করুন।'));return;}
  let extraFailures=0;
  for(const extra of extraFiles){
   const extraPath=user.id+'/'+applicationId+'/'+crypto.randomUUID()+'-'+(extra.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'supporting-document');
   const extraUpload=await db.storage.from('seller-application-documents').upload(extraPath,extra,{upsert:false,contentType:extra.type});
   if(extraUpload.error){extraFailures++;continue;}
   const extraMeta=await db.from('seller_application_documents').insert({application_id:applicationId,user_id:user.id,document_type:$('sellerExtraDocType').value,object_path:extraPath,original_name:extra.name,mime_type:extra.type,byte_size:extra.size});
   if(extraMeta.error){const cleanup=await db.storage.from('seller-application-documents').remove([extraPath]);extraFailures++;if(cleanup.error)console.error('Seller supporting document cleanup failed',cleanup.error);}
  }
  pendingSellerApplicationId=null;pendingSellerApplicationOwnerId=null;
  $('sellerPrimaryDoc').value='';if($('sellerExtraDocs'))$('sellerExtraDocs').value='';
  say('sellerMsg','ব্যবসায়িক কাগজপত্রসহ আবেদন জমা হয়েছে। Admin যাচাই করে সিদ্ধান্ত দেবেন।'+(extraFailures?' অতিরিক্ত '+extraFailures+'টি ফাইল যুক্ত হয়নি; একই আবেদনে আবার চেষ্টা করুন।':''));
  await loadAccountActivity();
 }catch(error){
  say('sellerMsg','আবেদন প্রক্রিয়া সম্পন্ন হয়নি: '+(error?.message||'অজানা নেটওয়ার্ক/সার্ভার সমস্যা')+'। একই আবেদন আবার চেষ্টা করুন।');
 }finally{
  sellerApplicationInFlight=false;
  if(button)button.disabled=false;
 }
}
async function submitProduct(){
 if(productSubmissionInFlight){say('productMsg','আগের পণ্য জমার অনুরোধ চলছে। অনুগ্রহ করে অপেক্ষা করুন।');return;}
 if(!user||profile?.role!=='seller'||!profile.is_active){say('productMsg','অনুমোদিত সক্রিয় বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const title=$('productTitle').value.trim(),summary=$('productSummary').value.trim(),priceInput=$('productPrice').value.trim(),price=Number(priceInput),deliveryType=$('deliveryType').value;
 if(deliveryType==='digital_file'&&!DIGITAL_FILE_UPLOAD_ENABLED){say('productMsg','ডিজিটাল ফাইল আপলোড এখনো চালু নয়।');return;}
 if(deliveryType!=='digital_file'&&deliveryType!=='service'){say('productMsg','সঠিক পণ্যের ধরন নির্বাচন করুন।');return;}
 const file=deliveryType==='digital_file'?$('productFile')?.files?.[0]:null;
 if(deliveryType==='digital_file'&&!file){say('productMsg','ডিজিটাল পণ্যের জন্য ফাইল নির্বাচন করুন।');return;}
 if(file&&(file.size<1||file.size>52428800)){say('productMsg','ফাইলের আকার ৫০ MB-এর মধ্যে হতে হবে।');return;}
 const description=$('productDescription').value.trim(),category=$('productCategory').value.trim(),priceMinor=Math.round(price*100);
 if(title.length<3||title.length>160||summary.length<10||summary.length>500||description.length<20||description.length>10000||category.length<2||category.length>100||!priceInput||!Number.isFinite(price)||price<0||!Number.isSafeInteger(priceMinor)){say('productMsg','নাম ৩–১৬০, ক্যাটাগরি ২–১০০, সংক্ষিপ্ত বিবরণ ১০–৫০০ এবং বিস্তারিত ২০–১০,০০০ অক্ষরের মধ্যে দিন; মূল্যও সঠিক হতে হবে।');return;}
 const payload={seller_id:user.id,title,slug:slug(title),summary,description,category,price_minor:priceMinor,delivery_type:deliveryType,status:deliveryType==='digital_file'?'draft':'pending_review'};
 const button=$('submitProductBtn');
 productSubmissionInFlight=true;
 if(button)button.disabled=true;
 try{
  const {data,error}=await db.from('products').insert(payload).select('id,status').maybeSingle();
  if(error||!data){say('productMsg','পণ্য জমা হয়নি: '+(error?.message||'নতুন পণ্যের রেকর্ড নিশ্চিত করা যায়নি।'));return;}
  if(deliveryType==='digital_file'){
   say('productMsg','ডিজিটাল পণ্যের Draft তৈরি হয়েছে। এখন ফাইলের byte validation চলছে…');
   await uploadProductFile(data.id,'productFile');
  }else{
   say('productMsg','পণ্য Admin পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');
   await loadAccountActivity();
  }
 }catch(error){
  say('productMsg','পণ্য জমা সম্পন্ন হয়নি: '+(error?.message||'অজানা নেটওয়ার্ক/সার্ভার সমস্যা')+'। আবার চেষ্টা করুন।');
 }finally{
  productSubmissionInFlight=false;
  if(button)button.disabled=false;
 }
}
let adminUsersOffset=0;
const ADMIN_USER_PAGE_SIZE=50;
async function loadAdminUsers(append=false){
 const host=$('adminUsers');
 if(!host)return;
 const query=$('adminUserSearch')?.value.trim()||'';
 const start=append?adminUsersOffset:0;
 let request=db.from('profiles')
  .select('id,display_name,role,is_active,created_at')
  .order('created_at',{ascending:false})
  .range(start,start+ADMIN_USER_PAGE_SIZE-1);
 if(query){
  if(/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(query))request=request.eq('id',query);
  else request=request.ilike('display_name','%'+query+'%');
 }
 const {data,error}=await request;
 if(error){
  if(!append)host.innerHTML='<p>ব্যবহারকারীর তালিকা লোড হয়নি: '+esc(error.message)+'</p>';
  say('adminMsg','ব্যবহারকারীর তালিকা পড়তে ব্যর্থ। Admin অনুমতি ও RLS পরীক্ষা করুন।');
  $('adminUsersMoreBtn')?.classList.add('hidden');
  return;
 }
 if(!append){host.replaceChildren();adminUsersOffset=0;}
 const rows=data||[];
 if(!rows.length&&!append){
  host.textContent=query?'এই নামে কোনো ব্যবহারকারী পাওয়া যায়নি।':'এখনো কোনো ব্যবহারকারী নেই।';
 }
 if(rows.length){
  host.insertAdjacentHTML('beforeend',rows.map(x=>'<article class="tile"><b>'+esc(x.display_name||'নাম দেওয়া হয়নি')+'</b><p>ভূমিকা: '+esc(x.role)+' · অবস্থা: '+(x.is_active?'সক্রিয়':'নিষ্ক্রিয়')+'</p><p class="small">অ্যাকাউন্ট তৈরি: '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p><p class="small">User ID: '+esc(x.id)+'</p><label class="field">অ্যাকাউন্ট পরিবর্তনের কারণ<input id="admin-account-reason-'+x.id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><button class="btn" data-account-toggle="'+x.id+'" data-active="'+(!x.is_active)+'">'+(x.is_active?'অ্যাকাউন্ট বন্ধ':'অ্যাকাউন্ট চালু')+'</button></article>').join(''));
  adminUsersOffset+=rows.length;
 }
 $('adminUsersMoreBtn')?.classList.toggle('hidden',rows.length<ADMIN_USER_PAGE_SIZE);
}
async function verifyAccountLifecyclePassword(){
 const password=$('accountLifecyclePassword')?.value||'';
 const expectedUserId=user?.id;
 const email=user?.email;
 if(!password||!expectedUserId||!email){say('accountLifecycleMsg','নিরাপত্তা যাচাইয়ের জন্য আপনার বর্তমান পাসওয়ার্ড লিখুন।');return false;}
 const {data,error}=await db.auth.signInWithPassword({email,password});
 $('accountLifecyclePassword').value='';
 if(error){say('accountLifecycleMsg','পাসওয়ার্ড যাচাই হয়নি: '+error.message);return false;}
 if(!data?.user?.id||data.user.id!==expectedUserId){
  await db.auth.signOut();
  user=null;profile=null;
  $('accountLifecyclePanel').classList.add('hidden');
  say('accountLifecycleMsg','নিরাপত্তা যাচাইয়ে অ্যাকাউন্ট পরিচয় মেলেনি। নিরাপত্তার জন্য আবার লগইন করুন।');
  await refresh();
  return false;
 }
 return true;
}
async function loadAccountLifecycle(){
 const panel=$('accountLifecyclePanel');
 if(!panel||!user||!profile)return;
 panel.classList.remove('hidden');
  $('requestReactivationBtn').classList.toggle('hidden',profile.is_active);
 const {data,error}=await db.from('account_lifecycle_requests')
  .select('id,request_type,status,reason,admin_note,scheduled_for,requested_at')
  .eq('user_id',user.id).order('requested_at',{ascending:false}).limit(10);
 $('myAccountLifecycleRequests').innerHTML=error
  ?'<p>অ্যাকাউন্ট অনুরোধের অবস্থা পড়া যায়নি: '+esc(error.message)+'</p>'
  :((data||[]).length?(data||[]).map(x=>'<article class="tile"><b>'+esc(({reactivation:'পুনরায় চালু',deletion:'স্থায়ী মুছে ফেলা',admin_status_change:'Admin অবস্থা পরিবর্তন'})[x.request_type]||x.request_type)+'</b><p>অবস্থা: '+esc(x.status)+'</p>'+(x.scheduled_for?'<p>নির্ধারিত সময়: '+esc(new Date(x.scheduled_for).toLocaleString('bn-BD'))+'</p>':'')+(x.admin_note?'<p>Admin নোট: '+esc(x.admin_note)+'</p>':'')+(x.request_type==='deletion'&&['requested','approved'].includes(x.status)?'<button class="btn" data-cancel-account-deletion="'+x.id+'">মুছে ফেলার অনুরোধ বাতিল</button>':'')+'</article>').join(''):'কোনো অ্যাকাউন্ট অনুরোধ নেই।');
}
async function loadAdminLifecycleRequests(){
 const host=$('adminLifecycleRequests');if(!host)return;
 const {data,error}=await db.from('account_lifecycle_requests')
  .select('id,user_id,request_type,status,reason,admin_note,scheduled_for,requested_at,reviewed_by,reviewed_at,completed_at')
  .order('requested_at',{ascending:false}).limit(100);
 if(error){host.textContent='অ্যাকাউন্ট অনুরোধ লোড হয়নি: '+error.message;$('adminPendingLifecycleCount').textContent='!';return;}
 $('adminPendingLifecycleCount').textContent=String((data||[]).filter(x=>x.status==='requested').length);
 host.innerHTML=(data||[]).length?(data||[]).map(x=>'<article class="tile"><b>'+esc(({reactivation:'পুনরায় চালুর অনুরোধ',deletion:'স্থায়ী মুছে ফেলার অনুরোধ',admin_status_change:'Admin অবস্থা পরিবর্তনের ইতিহাস'})[x.request_type]||x.request_type)+'</b><p>User ID: '+esc(x.user_id)+'</p><p>'+esc(x.reason)+'</p><p>অবস্থা: '+esc(x.status)+(x.scheduled_for?' · নির্ধারিত: '+esc(new Date(x.scheduled_for).toLocaleString('bn-BD')):'')+'</p>'+(x.admin_note?'<p>Admin সিদ্ধান্ত: '+esc(x.admin_note)+'</p>':'')+(x.reviewed_at?'<p>পর্যালোচনার সময়: '+esc(new Date(x.reviewed_at).toLocaleString('bn-BD'))+'</p>':'')+(x.reviewed_by?'<p>পর্যালোচক ID: '+esc(x.reviewed_by)+'</p>':'')+(x.completed_at?'<p>সম্পন্নের সময়: '+esc(new Date(x.completed_at).toLocaleString('bn-BD'))+'</p>':'')+(x.status==='requested'?'<label class="field">Admin সিদ্ধান্তের কারণ<input id="lifecycle-review-reason-'+x.id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><div class="row"><button class="btn primary" data-lifecycle-review="'+x.id+'" data-decision="approve">অনুমোদন</button><button class="btn" data-lifecycle-review="'+x.id+'" data-decision="reject">প্রত্যাখ্যান</button></div>':(x.request_type==='deletion'&&['approved','processing'].includes(x.status)?'<button class="btn" data-process-account-deletion="'+x.id+'">'+(x.status==='processing'?'মুছে ফেলার প্রক্রিয়া আবার চালান':'নির্ধারিত সময় হলে মুছে ফেলার প্রক্রিয়া চালান')+'</button>':''))+'</article>').join(''):'কোনো অপেক্ষমাণ অ্যাকাউন্ট অনুরোধ নেই।';
}
async function loadQueues(){
 const a=await db.from('seller_applications').select('id,user_id,legal_name,shop_name,description,contact_phone,business_identifier_type,business_identifier_number,created_at').eq('status','pending').order('created_at');
 $('adminPendingSellerCount').textContent=a.error?'!':String(a.data?.length||0);
 if(a.error){$('sellerQueue').innerHTML='<p>'+esc(a.error.message)+'</p>';}else{
  const cards=await Promise.all((a.data||[]).map(async x=>{
   const docs=await db.from('seller_application_documents').select('document_type,object_path,original_name,mime_type,byte_size,created_at').eq('application_id',x.id).order('created_at');
   let docHtml=docs.error?'<p>কাগজপত্র লোড হয়নি: '+esc(docs.error.message)+'</p>':(docs.data?.length?'<ul>'+ (await Promise.all(docs.data.map(async d=>{const signed=await db.storage.from('seller-application-documents').createSignedUrl(d.object_path,300);return '<li>'+esc(d.document_type)+' · '+esc(d.original_name)+' · '+Math.ceil(d.byte_size/1024)+' KB '+(signed.error?'(নিরাপদ লিংক তৈরি হয়নি)':'<a target="_blank" rel="noopener" href="'+esc(signed.data.signedUrl)+'">প্রমাণপত্র দেখুন</a>');}))).join('')+'</ul>':'<p class="small">প্রমাণপত্র এখনো নেই—অনুমোদন করা যাবে না।</p>');
   return '<article class="tile"><b>'+esc(x.shop_name)+'</b><p>'+esc(x.legal_name)+' · '+esc(x.contact_phone)+'</p><p>'+esc(x.description)+'</p><p>পরিচয়পত্র: '+esc(x.business_identifier_type||'নেই')+' · নম্বর: '+esc(x.business_identifier_number||'নেই')+'</p><p>আবেদনকারী: '+esc(x.user_id)+'</p>'+docHtml+'<input class="field" id="seller-review-note-'+x.id+'" maxlength="500" placeholder="পর্যালোচনা নোট; প্রত্যাখ্যানে কারণ আবশ্যক"><div class="row"><button class="btn primary" data-seller="'+x.id+'" data-approve="true" '+(!docs.data?.some(d=>d.document_type===x.business_identifier_type)?'disabled':'')+'>অনুমোদন</button><button class="btn" data-seller="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>';
  }));
  $('sellerQueue').innerHTML=cards.join('')||'কোনো অপেক্ষমাণ আবেদন নেই।';
 }
 const p=await db.from('products').select('id,title,summary,description,category,price_minor,delivery_type,created_at,seller_id').eq('status','pending_review').order('created_at');
 $('adminPendingProductCount').textContent=p.error?'!':String(p.data?.length||0);
 $('productQueue').innerHTML=p.error?'<p>'+esc(p.error.message)+'</p>':(p.data.length?p.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>'+esc(x.category)+' · '+(x.delivery_type==='service'?'সেবা':'ডিজিটাল ফাইল')+' · '+money(x.price_minor)+'</p><p>'+esc(x.summary)+'</p><details><summary>পূর্ণ বিবরণ ও জমার তথ্য</summary><p>'+esc(x.description||'বিস্তারিত দেওয়া হয়নি।')+'</p><p class="small">বিক্রেতা ID: '+esc(x.seller_id)+' · জমা: '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p></details><label class="field">পর্যালোচনার নোট<input id="product-review-note-'+x.id+'" maxlength="500" placeholder="প্রত্যাখ্যান করলে কমপক্ষে ৫ অক্ষরের কারণ লিখুন"></label><div class="row"><button class="btn primary" data-product="'+x.id+'" data-approve="true">প্রকাশ অনুমোদন</button><button class="btn" data-product="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ পণ্য নেই।');
 const payouts=await db.from('seller_payout_requests').select('id,seller_id,amount_minor,status,seller_note,admin_note,created_at').in('status',['requested','approved']).order('created_at');
 $('adminPendingPayoutCount').textContent=payouts.error?'!':String(payouts.data?.filter(x=>x.status==='requested').length||0);
 $('adminPayouts').innerHTML=payouts.error?'<p>'+esc(payouts.error.message)+'</p>':(payouts.data?.length?payouts.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+'</b><p>বিক্রেতা: '+esc(x.seller_id)+' · '+esc(x.status)+'</p>'+(x.seller_note?'<p>'+esc(x.seller_note)+'</p>':'')+'<input class="field" id="payout-note-'+x.id+'" maxlength="500" placeholder="অ্যাডমিন নোট"><div class="row">'+(x.status==='requested'?'<button class="btn primary" data-payout="'+x.id+'" data-action="approve">অনুমোদন</button><button class="btn" data-payout="'+x.id+'" data-action="reject">প্রত্যাখ্যান</button>':(PAYOUT_SETTLEMENT_ENABLED?'<input class="field" id="transfer-ref-'+x.id+'" maxlength="200" placeholder="বাহ্যিক ট্রান্সফার রেফারেন্স"><button class="btn primary" data-payout="'+x.id+'" data-action="mark_paid">বাহ্যিক পেমেন্ট সম্পন্ন—রেকর্ড করুন</button>':'<p class="muted">দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও যাচাই না হওয়া পর্যন্ত পেমেন্ট সম্পন্ন রেকর্ড বন্ধ আছে।</p>'))+'</div></article>').join(''):'কোনো অপেক্ষমাণ পেআউট অনুরোধ নেই।');
 if(REFUND_REQUESTS_ENABLED){
 const manual=await db.from('manual_payment_submissions').select('id,order_id,customer_id,method,sender_phone,transaction_reference,amount_minor,created_at').eq('status','submitted').order('created_at',{ascending:true}).limit(100);
 const manualOrderIds=(manual.data||[]).map(x=>x.order_id);
 const manualOrders=manualOrderIds.length?await db.from('orders').select('id,order_number').in('id',manualOrderIds):{data:[],error:null};
 const manualOrderMap=new Map((manualOrders.data||[]).map(x=>[x.id,x.order_number]));
 $('adminManualPaymentCount').textContent=manual.error?'!':String(manual.data?.length||0);
 $('adminManualPayments').innerHTML=manual.error?'<p>Manual Payment queue লোড হয়নি: '+esc(manual.error.message)+'</p>':(manual.data?.length?manual.data.map(x=>'<article class="tile"><b>'+esc(manualOrderMap.get(x.order_id)||x.order_id)+' · '+money(x.amount_minor)+'</b><p>'+esc(x.method==='bkash'?'bKash PRA/Merchant':'Nagad Merchant')+' · প্রেরক: '+esc(x.sender_phone)+'</p><p>Transaction ID: <b>'+esc(x.transaction_reference)+'</b></p><p class="small">Customer ID: '+esc(x.customer_id)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p><label class="field">প্রত্যাখ্যানের কারণ<input id="manual-payment-note-'+x.id+'" maxlength="500"></label><div class="row"><button class="btn primary" data-manual-review="'+x.id+'" data-approve="true">লেনদেন মিলেছে—Paid নিশ্চিত</button><button class="btn" data-manual-review="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div><p class="small">নিজের bKash/Nagad অ্যাকাউন্টে Transaction ID, প্রেরকের নম্বর ও সঠিক পরিমাণ মিলিয়ে নিন।</p></article>').join(''):'কোনো অপেক্ষমাণ Manual Payment নেই।');
 const refunds=await db.from('refund_requests').select('id,order_id,customer_id,payment_record_id,amount_minor,status,review_class,customer_reason,review_reason,approved_by,created_at').in('status',['requested','approved']).order('created_at',{ascending:false}).limit(100);
 $('adminPendingRefundCount').textContent=refunds.error?'!':String(refunds.data?.filter(x=>x.status==='requested').length||0);
 const refundOrderIds=(refunds.data||[]).map(x=>x.order_id);
 const refundOrders=refundOrderIds.length?await db.from('orders').select('id,order_number').in('id',refundOrderIds):{data:[],error:null};
 const refundOrderMap=new Map((refundOrders.data||[]).map(x=>[x.id,x.order_number]));
 $('adminRefundQueue').innerHTML=refunds.error?'<p>রিফান্ড কিউ লোড হয়নি: '+esc(refunds.error.message)+'</p>':(refunds.data?.length?refunds.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+' · '+esc(refundOrderMap.get(x.order_id)||x.order_id)+'</b><p>গ্রাহক: '+esc(x.customer_id)+' · অবস্থা: '+esc(x.status)+' · '+esc(x.review_class==='exception_review'?'বিশেষ পর্যালোচনা':'সাধারণ পর্যালোচনা')+'</p><p>'+esc(x.customer_reason)+'</p>'+(x.review_reason?'<p>পর্যালোচনা: '+esc(x.review_reason)+'</p>':'')+(x.status==='requested'?'<label class="field">অ্যাডমিনের সিদ্ধান্তের কারণ<input id="refund-review-note-'+x.id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><div class="row"><button class="btn primary" data-refund-review="'+x.id+'" data-decision="approved">অনুমোদন</button><button class="btn" data-refund-review="'+x.id+'" data-decision="rejected">প্রত্যাখ্যান</button></div>':'<p class="notice">অনুমোদিত। বাহ্যিক পেমেন্ট প্রোভাইডার থেকে Refund সম্পন্ন ও প্রমাণ যাচাই না হওয়া পর্যন্ত completion বন্ধ। দ্বিতীয় আলাদা Admin-কে রেকর্ড করতে হবে।</p><label class="field">Provider reference<input disabled placeholder="Provider integration / confirmation pending"></label><label class="field">Refund proof reference<input disabled placeholder="Verified proof required"></label><button class="btn" disabled>বাহ্যিক Refund সম্পন্ন—রেকর্ড (বন্ধ)</button>')+'</article>').join(''):'কোনো অপেক্ষমাণ রিফান্ড নেই।');
 } else {
  $('adminPendingRefundCount').textContent='বন্ধ';
  $('adminRefundQueue').closest('.panel')?.classList.add('hidden');
 }
 const o=await db.from('orders').select('id,order_number,customer_id,status,total_minor,created_at').order('created_at',{ascending:false}).limit(50);
 $('adminRecentOrderCount').textContent=o.error?'!':String(o.data?.length||0);
 const orderIds=(o.data||[]).map(x=>x.id);
 const events=orderIds.length?await db.from('order_status_events').select('order_id,old_status,new_status,note,changed_at').in('order_id',orderIds).order('changed_at',{ascending:false}).limit(150):{data:[],error:null};
 const orderItems=orderIds.length?await db.from('order_items').select('order_id,product_title_snapshot,quantity,unit_price_minor,line_total_minor').in('order_id',orderIds).order('created_at',{ascending:true}):{data:[],error:null};
 const adminItemsByOrder=new Map();for(const item of orderItems.data||[]){const list=adminItemsByOrder.get(item.order_id)||[];list.push(item);adminItemsByOrder.set(item.order_id,list);}
 const history=new Map();
 for(const ev of events.data||[]){const list=history.get(ev.order_id)||[];list.push(ev);history.set(ev.order_id,list);}
 $('adminOrders').innerHTML=o.error?'<p>'+esc(o.error.message)+'</p>':(o.data.length?o.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+'</b><p>গ্রাহক: '+esc(x.customer_id)+'</p><p>'+esc(x.status)+' · '+money(x.total_minor)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p>'+((adminItemsByOrder.get(x.id)||[]).length?'<div class="stack">'+adminItemsByOrder.get(x.id).map(i=>'<div class="cart-line"><div>'+esc(i.product_title_snapshot)+'<div class="small">'+i.quantity+' টি × '+money(i.unit_price_minor)+'</div></div><b>'+money(i.line_total_minor)+'</b></div>').join('')+'</div>':'<p class="small muted">অর্ডার আইটেম পাওয়া যায়নি।</p>')+'<input class="field" id="note-'+x.id+'" maxlength="500" placeholder="অর্ডার নোট (ঐচ্ছিক)">'+(x.status==='paid'?'<button class="btn primary" data-order="'+x.id+'" data-next="processing">প্রসেসিং শুরু</button><button class="btn" data-order="'+x.id+'" data-next="completed">সম্পন্ন</button>':x.status==='processing'?'<button class="btn primary" data-order="'+x.id+'" data-next="completed">সম্পন্ন</button>':'')+((history.get(x.id)||[]).length?'<details><summary>অবস্থার ইতিহাস</summary>'+(history.get(x.id)||[]).map(ev=>'<p>'+esc(ev.old_status||'শুরু')+' → '+esc(ev.new_status)+' · '+esc(new Date(ev.changed_at).toLocaleString('bn-BD'))+(ev.note?' · '+esc(ev.note):'')+'</p>').join('')+'</details>':'')+'</article>').join(''):'এখনো কোনো অর্ডার নেই।');
 await loadAdminLifecycleRequests();
}

$('catalogSearch')?.addEventListener('input',renderCatalog);
$('catalogCategory')?.addEventListener('change',renderCatalog);
$('catalogSort')?.addEventListener('change',renderCatalog);
$('catalogClear')?.addEventListener('click',()=>{$('catalogSearch').value='';$('catalogCategory').value='';$('catalogSort').value='newest';renderCatalog();});
$('catalogMoreBtn')?.addEventListener('click',loadMoreCatalog);
$('manualPaymentMethod')?.addEventListener('change',updateManualPaymentReceiver);
document.addEventListener('submit',event=>{if(event.target?.id!=='loginForm')return;event.preventDefault();auth('login');});
document.addEventListener('click',async e=>{
 const b=e.target.closest('button');if(!b)return;
 if(b.id==='requestReactivationBtn'){
  const reason=$('accountLifecycleReason').value.trim();
  if(reason.length<5||reason.length>500){say('accountLifecycleMsg','পুনরায় চালুর কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  if(!await verifyAccountLifecyclePassword())return;
  const {error}=await db.rpc('request_account_reactivation',{p_reason:reason});
  say('accountLifecycleMsg',error?'অনুরোধ জমা হয়নি: '+error.message:'পুনরায় চালুর অনুরোধ Admin-এর কাছে জমা হয়েছে।');
  if(!error){$('accountLifecycleReason').value='';await loadAccountLifecycle();}return;
 }
 if(b.id==='requestAccountDeletionBtn'){
  const reason=$('accountLifecycleReason').value.trim();
  if(reason.length<5||reason.length>500){say('accountLifecycleMsg','মুছে ফেলার কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  if(!confirm('স্থায়ী মুছে ফেলার অনুরোধ জমা দেবেন? অনুমোদনের পর ৩০ দিনের অপেক্ষার সময় থাকবে।'))return;
  if(!await verifyAccountLifecyclePassword())return;
  const {error}=await db.rpc('request_account_deletion',{p_reason:reason});
  say('accountLifecycleMsg',error?'অনুরোধ জমা হয়নি: '+error.message:'স্থায়ী মুছে ফেলার অনুরোধ জমা হয়েছে। Admin যাচাই ও ৩০ দিনের অপেক্ষার পরই প্রক্রিয়া চলবে।');
  if(!error){$('accountLifecycleReason').value='';await loadAccountLifecycle();}return;
 }
 if(b.dataset.cancelAccountDeletion){
  const {data,error}=await db.rpc('cancel_account_deletion',{p_request_id:b.dataset.cancelAccountDeletion});
  say('accountLifecycleMsg',error?'অনুরোধ বাতিল হয়নি: '+error.message:(data?'মুছে ফেলার অনুরোধ বাতিল হয়েছে।':'অনুরোধটি আর বাতিলযোগ্য নয়।'));
  await loadAccountLifecycle();return;
 }
 if(b.dataset.accountToggle){
  const reason=$('admin-account-reason-'+b.dataset.accountToggle)?.value.trim()||'';
  if(reason.length<5||reason.length>500){say('adminMsg','অ্যাকাউন্ট পরিবর্তনের কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  const {error}=await db.rpc('admin_set_account_status',{p_user_id:b.dataset.accountToggle,p_active:b.dataset.active==='true',p_reason:reason});
  say('adminMsg',error?'অ্যাকাউন্টের অবস্থা বদলায়নি: '+error.message:'অ্যাকাউন্টের অবস্থা পরিবর্তন ও অডিট রেকর্ড হয়েছে।');
  await loadAdminUsers(false);await loadAdminLifecycleRequests();return;
 }
 if(b.dataset.lifecycleReview){
  const reason=$('lifecycle-review-reason-'+b.dataset.lifecycleReview)?.value.trim()||'';
  if(reason.length<5||reason.length>500){say('adminMsg','সিদ্ধান্তের কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  const {error}=await db.rpc('admin_review_account_lifecycle_request',{p_request_id:b.dataset.lifecycleReview,p_decision:b.dataset.decision,p_reason:reason});
  say('adminMsg',error?'অ্যাকাউন্ট অনুরোধের সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'অ্যাকাউন্ট অনুরোধ পর্যালোচনা হয়েছে। স্থায়ী মুছে ফেলার ক্ষেত্রে ৩০ দিনের অপেক্ষা শুরু হয়েছে।');
  await loadAdminLifecycleRequests();return;
 }
 if(b.dataset.processAccountDeletion){
  if(accountDeletionInFlight)return;
  if(!confirm('এই অ্যাকাউন্টের বাধ্যবাধকতা আবার যাচাই করে ব্যক্তিগত তথ্য মুছে ফেলার প্রক্রিয়া চালাবেন?'))return;
  accountDeletionInFlight=true;b.disabled=true;
  try{
   const {data,error}=await db.functions.invoke('process-account-deletion',{body:{requestId:b.dataset.processAccountDeletion}});
   say('adminMsg',error?'মুছে ফেলার প্রক্রিয়া সম্পন্ন হয়নি: '+error.message:(data?.success?'অ্যাকাউন্টের Auth soft-delete ও anonymization সম্পন্ন হয়েছে।':'মুছে ফেলার ফলাফল যাচাই করুন।'));
   await loadAdminLifecycleRequests();
  }catch(error){
   say('adminMsg','মুছে ফেলার প্রক্রিয়া সম্পন্ন হয়নি: '+(error?.message||'অজানা নেটওয়ার্ক/সার্ভার সমস্যা')+'। একই অনুরোধ আবার চেষ্টা করুন।');
  }finally{
   accountDeletionInFlight=false;
   b.disabled=false;
  }
  return;
 }

 if(b.id==='submitManualPaymentBtn')return submitManualPayment();
 if(b.dataset.manualReview){
  const approve=b.dataset.approve==='true',id=b.dataset.manualReview,note=$('manual-payment-note-'+id)?.value.trim()||'';
  if(!approve&&(note.length<5||note.length>500)){say('adminMsg','প্রত্যাখ্যানের কারণ ৫–৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  if(approve&&!confirm('নিজের bKash/Nagad অ্যাকাউন্টে Transaction ID, প্রেরকের নম্বর ও সঠিক পরিমাণ মিলিয়ে টাকা পেয়েছেন?'))return;
  b.disabled=true;const {error}=await db.functions.invoke('manual-payment-review',{body:{action:'review',submission_id:id,approve,note}});
  say('adminMsg',error?'Manual Payment পর্যালোচনা হয়নি: '+error.message:(approve?'পেমেন্ট যাচাই হয়েছে; অর্ডার Paid এবং Seller NET হিসাব পোস্ট হয়েছে।':'Manual Payment প্রত্যাখ্যাত হয়েছে।'));
  await loadQueues();await loadAccountActivity();return;
 }
 if(b.id==='requestRefundBtn'){
  if(!REFUND_REQUESTS_ENABLED){say('refundMsg','Live Database প্রস্তুত ও Release Gate পাস না হওয়া পর্যন্ত Refund request বন্ধ আছে।');return;}
  const paymentId=$('refundPaymentSelect').value;
  const amount=Number($('refundAmount').value);
  const reason=$('refundReason').value.trim();
  const max=Number($('refundPaymentSelect').selectedOptions[0]?.dataset.remaining||0);
  if(!paymentId||!Number.isFinite(amount)||amount<=0||Math.round(amount*100)>max){say('refundMsg','সঠিক পেমেন্ট নির্বাচন করে অবশিষ্ট সীমার মধ্যে Refund amount লিখুন।');return;}
  if(reason.length<5||reason.length>500){say('refundMsg','Refund-এর কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  const {data,error}=await db.rpc('request_order_refund',{p_payment_record_id:paymentId,p_amount_minor:Math.round(amount*100),p_reason:reason});
  say('refundMsg',error?'রিফান্ড অনুরোধ জমা হয়নি: '+error.message:'রিফান্ড অনুরোধ জমা হয়েছে। Admin পর্যালোচনা করবেন; এটি টাকা ফেরত পাঠানো নয়।');
  if(!error){$('refundAmount').value='';$('refundReason').value='';await loadAccountActivity();}
  return;
 }
 if(b.dataset.refundReview){
  if(!REFUND_REQUESTS_ENABLED){say('adminMsg','Live Database প্রস্তুত ও Release Gate পাস না হওয়া পর্যন্ত Refund review বন্ধ আছে।');return;}
  const reason=$('refund-review-note-'+b.dataset.refundReview)?.value.trim()||'';
  if(reason.length<5||reason.length>500){say('adminMsg','রিফান্ড সিদ্ধান্তের কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  const {error}=await db.rpc('admin_review_order_refund',{p_refund_request_id:b.dataset.refundReview,p_decision:b.dataset.decision,p_reason:reason});
  say('adminMsg',error?'রিফান্ড সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'রিফান্ড সিদ্ধান্ত সংরক্ষিত হয়েছে।');return loadQueues();
 }
 if(b.dataset.refundComplete){
  if(!REFUND_COMPLETION_ENABLED){say('adminMsg','Provider integration, external confirmation এবং Release Gate সম্পন্ন না হওয়া পর্যন্ত Refund completion বন্ধ।');return;}
  const id=b.dataset.refundComplete;
  const {error}=await db.rpc('admin_complete_order_refund',{p_refund_request_id:id,p_provider_reference:$('refund-provider-'+id)?.value.trim(),p_proof_reference:$('refund-proof-'+id)?.value.trim(),p_reason:$('refund-complete-reason-'+id)?.value.trim()});
  say('adminMsg',error?'রিফান্ড completion হয়নি: '+error.message:'বাহ্যিক Refund reference ও ledger posting রেকর্ড হয়েছে।');return loadQueues();
 }
 if(b.id==='requestPayoutBtn'){
  const amount=Number($('payoutAmount').value);
  if(!Number.isFinite(amount)||amount<=0){say('authMsg','সঠিক পেআউটের পরিমাণ লিখুন।');return;}
  const minor=Math.round(amount*100);
  const {data,error}=await db.rpc('request_seller_payout',{p_amount_minor:minor,p_seller_note:$('payoutNote').value.trim()||null});
  say('authMsg',error?'পেআউট অনুরোধ জমা হয়নি: '+error.message:'পেআউট অনুরোধ জমা হয়েছে। অ্যাডমিন যাচাই করবেন; এটি টাকা পাঠানো নয়।');
  if(!error){$('payoutAmount').value='';$('payoutNote').value='';await loadAccountActivity();}return;
 }
 if(b.dataset.cancelPayout){const {data,error}=await db.rpc('cancel_seller_payout_request',{p_request_id:b.dataset.cancelPayout});say('authMsg',error?'অনুরোধ বাতিল হয়নি: '+error.message:(data?'পেআউট অনুরোধ বাতিল হয়েছে।':'অনুরোধটি আর বাতিলযোগ্য নয়।'));return loadAccountActivity();}
 if(b.dataset.payout){const id=b.dataset.payout,action=b.dataset.action;if(action==='mark_paid'&&!PAYOUT_SETTLEMENT_ENABLED){say('adminMsg','দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও Release Gate যাচাই না হওয়া পর্যন্ত পেআউট settlement বন্ধ আছে।');return;}const {error}=await db.rpc('admin_review_seller_payout',{p_request_id:id,p_action:action,p_admin_note:$('payout-note-'+id)?.value.trim()||null,p_transfer_reference:$('transfer-ref-'+id)?.value.trim()||null});say('adminMsg',error?'পেআউট আপডেট হয়নি: '+error.message:(action==='mark_paid'?'বাহ্যিক ট্রান্সফার রেফারেন্সসহ পেআউট হিসাব পোস্ট হয়েছে।':'পেআউট অনুরোধ আপডেট হয়েছে।'));return loadQueues();}
 if(b.id==='adminUsersSearchBtn')return loadAdminUsers(false);
 if(b.id==='adminUsersMoreBtn')return loadAdminUsers(true);
 if(b.id==='togglePassword'){
  const input=$('authPassword');if(input){const reveal=input.type==='password';input.type=reveal?'text':'password';b.setAttribute('aria-pressed',String(reveal));b.setAttribute('aria-label',reveal?'পাসওয়ার্ড লুকান':'পাসওয়ার্ড দেখান');b.textContent=reveal?'🙈':'👁️';}return;
 }
 if(b.id==='saveProfileBtn')return saveProfile();
 if(b.id==='signupBtn')return auth('signup');if(b.id==='resetBtn')return auth('reset');if(b.id==='resendConfirmationBtn')return resendConfirmation();if(b.id==='requestEmailChangeBtn')return requestEmailChange();if(b.id==='saveNewPasswordBtn')return completePasswordRecovery();
 if(b.id==='logoutBtn'){const {error}=await db.auth.signOut();if(error){say('authMsg','লগআউট সম্পন্ন হয়নি: '+error.message);return;}user=null;profile=null;recoveryMode=false;say('authMsg','নিরাপদে লগআউট হয়েছে।');return refresh();}
 if(b.id==='applySellerBtn')return applySeller();if(b.id==='submitProductBtn')return submitProduct();
 if(b.dataset.uploadProduct)return uploadProductFile(b.dataset.uploadProduct);
 if(b.dataset.downloadProduct)return downloadProductFile(b.dataset.downloadProduct);
 if(b.dataset.productDetails){openProductDetails(b.dataset.productDetails);return;}
 if(b.id==='closeProductDialog'){$('productDialog').close();return;}
 if(b.id==='dialogAddToCart'&&selectedDialogProductId){addToCart(selectedDialogProductId);$('productDialog').close();return;}
 if(b.dataset.cartAdd){addToCart(b.dataset.cartAdd);return;}
 if(b.dataset.cartInc){cart.set(b.dataset.cartInc,Math.min(20,(cart.get(b.dataset.cartInc)||0)+1));renderCart();return;}
 if(b.dataset.cartDec){const n=(cart.get(b.dataset.cartDec)||0)-1;if(n<=0)cart.delete(b.dataset.cartDec);else cart.set(b.dataset.cartDec,n);renderCart();return;}
 if(b.dataset.cartRemove){cart.delete(b.dataset.cartRemove);renderCart();return;}
 if(b.id==='clearCartBtn'){cart.clear();renderCart();say('cartMsg','Cart খালি করা হয়েছে।');return;}
 if(b.id==='checkoutBtn')return checkoutCart();
 if(b.dataset.buyProduct)return placeOrder(b.dataset.buyProduct);
 if(b.dataset.cancelOrder){const {data,error}=await db.rpc('cancel_unpaid_order',{p_order_id:b.dataset.cancelOrder});if(data&&pendingCheckout?.orderId===b.dataset.cancelOrder){pendingCheckout=null;try{sessionStorage.removeItem('takiyahub_pending_checkout_v1');}catch(_){}}say('catalogMsg',error?'বাতিল হয়নি: '+error.message:(data?'অপরিশোধিত অর্ডার বাতিল হয়েছে।':'অর্ডারটি আর বাতিলযোগ্য নয়।'));return loadAccountActivity();}
 if(b.dataset.order){const {error}=await db.rpc('admin_advance_order',{p_order_id:b.dataset.order,p_next_status:b.dataset.next,p_note:$('note-'+b.dataset.order)?.value.trim()||null});say('adminMsg',error?'অর্ডার আপডেট হয়নি: '+error.message:'অর্ডারের অবস্থা আপডেট হয়েছে।');return loadQueues();}
 if(b.dataset.seller){const approve=b.dataset.approve==='true';const note=document.getElementById('seller-review-note-'+b.dataset.seller)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_seller_application',{p_application_id:b.dataset.seller,p_approve:approve,p_note:note});say('adminMsg',error?'বিক্রেতার সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'বিক্রেতার সিদ্ধান্ত সংরক্ষিত।');return loadQueues();}
 if(b.dataset.editProduct){
  const id=b.dataset.editProduct,title=$('edit-title-'+id)?.value.trim()||'',category=$('edit-category-'+id)?.value.trim()||'',summary=$('edit-summary-'+id)?.value.trim()||'',description=$('edit-description-'+id)?.value.trim()||'',priceInput=$('edit-price-'+id)?.value.trim()||'',price=Number(priceInput);
  const priceMinor=Math.round(price*100);
  if(title.length<3||title.length>160||summary.length<10||summary.length>500||description.length<20||description.length>10000||category.length<2||category.length>100||!priceInput||!Number.isFinite(price)||price<0||!Number.isSafeInteger(priceMinor)){say('productMsg','নাম, ক্যাটাগরি, সংক্ষিপ্ত ও বিস্তারিত বিবরণ এবং সঠিক মূল্য দিন।');return;}
  const current=await db.from('products').select('delivery_type').eq('id',id).eq('seller_id',user.id).maybeSingle();
  if(current.error||!current.data){say('productMsg','পণ্যের বর্তমান ধরন যাচাই করা যায়নি; নিরাপত্তার জন্য সম্পাদনা বন্ধ।');return;}
  const digital=current.data.delivery_type==='digital_file';
  const {data,error}=await db.from('products').update({title,slug:slug(title),category,summary,description,price_minor:priceMinor,status:digital?'draft':'pending_review'}).eq('id',id).eq('seller_id',user.id).in('status',['draft','rejected']).select('id').maybeSingle();
  if(error||!data){say('productMsg','পণ্য পুনরায় জমা হয়নি: '+(error?.message||'পণ্যটি আর সম্পাদনাযোগ্য নয়; অবস্থা বদলে থাকতে পারে।'));return;}
  if(digital){
   const input=$('file-'+id);
   if(input?.files?.length){await uploadProductFile(id);return;}
   const existing=await db.from('product_files').select('product_id').eq('product_id',id).maybeSingle();
   if(existing.error||!existing.data){say('productMsg','পণ্যের তথ্য Draft-এ সংরক্ষিত। পুনরায় জমা দিতে একটি ডিজিটাল ফাইল সংযুক্ত করুন।');await loadAccountActivity();return;}
   await validateExistingProductFile(id);return;
  }
  say('productMsg','সম্পাদিত পণ্য আবার Admin পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');
  await loadAccountActivity();return;
 }
 if(b.dataset.product){const approve=b.dataset.approve==='true';const note=document.getElementById('product-review-note-'+b.dataset.product)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_product_listing',{p_product_id:b.dataset.product,p_approve:approve,p_note:note});say('adminMsg',error?'পণ্যের সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'পণ্যের সিদ্ধান্ত সংরক্ষিত।');await loadQueues();return loadCatalog();}
});
function showPaymentReturnNotice(){
 const params=new URLSearchParams(window.location.search);
 if(params.get('payment')!=='return')return;
 // A provider redirect is not proof of settlement. Only the server-verified
 // order status shown under the signed-in account can confirm payment.
 const notice=$('paymentReturnNotice');
 if(notice){notice.textContent='পেমেন্ট পেজ থেকে ফিরে এসেছেন। Redirect পেমেন্ট নিশ্চিত করে না। আপনার অ্যাকাউন্টের অর্ডার তালিকায় অবস্থা দেখুন; সার্ভার যাচাই সম্পন্ন না হওয়া পর্যন্ত অর্ডার অপরিশোধিত থাকতে পারে।';notice.classList.remove('hidden');}
 const clean=new URL(window.location.href);
 clean.searchParams.delete('payment');
 clean.searchParams.delete('order');
 window.history.replaceState(null,'',clean.pathname+clean.search+clean.hash);
}
async function start(){
 showPaymentReturnNotice();
 if(!cfg.supabaseUrl||!cfg.supabaseAnonKey){$('configNotice').classList.remove('hidden');$('configNotice').textContent='সংযোগ সেটআপ বাকি: config.js-এ সঠিক Supabase Project URL ও public anon/publishable key দিতে হবে। Service-role key কখনো এখানে দেবেন না।';$('catalog').innerHTML='<div class="tile">Supabase সংযোগ কনফিগার না হওয়া পর্যন্ত বাস্তব ক্যাটালগ বন্ধ।</div>';return;}
 if(!window.supabase?.createClient){$('configNotice').classList.remove('hidden');$('configNotice').textContent='Supabase client library লোড হয়নি। ইন্টারনেট সংযোগ পরীক্ষা করুন।';return;}
 db=window.supabase.createClient(cfg.supabaseUrl,cfg.supabaseAnonKey);
 db.auth.onAuthStateChange((event)=>{if(event==='PASSWORD_RECOVERY'){recoveryMode=true;$('recoveryPanel').classList.remove('hidden');}if(event!=='INITIAL_SESSION')setTimeout(()=>refresh().catch(e=>say('authMsg','অ্যাকাউন্ট আপডেট লোড হয়নি: '+e.message)),0);});await refresh();
}
start().catch(e=>{say('authMsg','অ্যাপ চালু হয়নি: '+e.message);});
})();