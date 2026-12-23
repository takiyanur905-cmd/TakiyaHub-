(()=> {
'use strict';
const cfg=window.TAKIYAHUB_CONFIG||{};
const $=id=>document.getElementById(id);
const say=(id,msg)=>{const el=$(id);if(el)el.textContent=msg||''};
let db=null, user=null, profile=null, recoveryMode=false, pendingSellerApplicationId=null;
// Refund completion only records an externally confirmed refund; keep disabled until provider and live release gates pass.
const REFUND_COMPLETION_ENABLED = false;
// Live has no refund_requests table/RPCs yet; keep every refund UI/query fail-closed.
const REFUND_REQUESTS_ENABLED = false;
// Payment reconciliation Admin UI stays hidden until its reviewed SQL overlay
// is released to the hosted database and the provider-specific backend exists.
const PAYMENT_RECONCILIATION_ENABLED = false;
// Fail closed: settlement recording stays disabled until the active database schema
// enforces two-person approval and the isolated release gate has passed.
const PAYOUT_SETTLEMENT_ENABLED = false;
// Digital file transfers remain fail-closed until server-side type/content validation,
// current-state entitlement revocation, and isolated runtime tests pass.
const DIGITAL_FILE_TRANSFER_ENABLED = false;
const slug=s=>{const base=s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g,'').replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')||'product';return base+'-'+crypto.randomUUID().slice(0,8);};
const money=n=>new Intl.NumberFormat('bn-BD',{style:'currency',currency:'BDT',maximumFractionDigits:2}).format(n/100);
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
async function refresh(){
 $('adminPanel').classList.add('hidden');
 $('accountLifecyclePanel').classList.add('hidden');
 $('sellerQueue').replaceChildren();$('productQueue').replaceChildren();$('adminRefundQueue').replaceChildren();
 const {data:{session}}=await db.auth.getSession();user=session?.user||null;
 $('userBadge').textContent=user?(user.email||'সাইন ইন'):'অতিথি';
 $('logoutBtn').classList.toggle('hidden',!user);$('authPanel').classList.toggle('hidden',!!user);$('profilePanel').classList.toggle('hidden',!user);$('recoveryPanel').classList.toggle('hidden',!recoveryMode);
 profile=null;
 $('accountActivity').classList.add('hidden');
 if(user){const r=await db.from('profiles').select('display_name,phone,role,is_active').eq('id',user.id).maybeSingle();if(r.error){say('authMsg','প্রোফাইল পড়া যায়নি: '+r.error.message);}else{profile=r.data;$('profileText').textContent=(profile?.display_name||user.email)+' · ভূমিকা: '+(profile?.role||'customer')+' · '+(profile?.is_active?'সক্রিয়':'নিষ্ক্রিয়');$('profileDisplayName').value=profile?.display_name||'';$('profilePhone').value=profile?.phone||''; $('adminPanel').classList.toggle('hidden',profile?.role!=='admin'||!profile?.is_active);await loadAccountActivity();await loadAccountLifecycle();}}
 $('sellerApplicationPanel').classList.toggle('hidden',profile?.role==='seller'||profile?.role==='admin');
 $('sellerProductPanel').classList.toggle('hidden',!(profile?.role==='seller'&&profile?.is_active===true));
 await loadCatalog();if(profile?.role==='admin'&&profile.is_active){await loadQueues();await loadAdminUsers(false);}
}
async function loadAccountActivity(){
 $('accountActivity').classList.remove('hidden');
 const [applications,listings,files,orders]=await Promise.all([
  db.from('seller_applications').select('shop_name,status,review_note,created_at').eq('user_id',user.id).order('created_at',{ascending:false}).limit(5),
  db.from('products').select('id,title,summary,description,category,status,rejection_note,price_minor,delivery_type').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(20),
  db.from('product_files').select('product_id,original_name').eq('uploaded_by',user.id),
  db.from('orders').select('id,order_number,status,total_minor,created_at').eq('customer_id',user.id).order('created_at',{ascending:false}).limit(10)
 ]);
 $('mySellerStatus').innerHTML=applications.error?'<p>আবেদনের অবস্থা পড়া যায়নি: '+esc(applications.error.message)+'</p>':(applications.data.length?applications.data.map(x=>'<article class="tile"><b>'+esc(x.shop_name)+'</b><p>অবস্থা: '+esc(x.status)+'</p>'+(x.review_note?'<p>'+esc(x.review_note)+'</p>':'')+'</article>').join(''):'এখনো কোনো বিক্রেতা আবেদন জমা হয়নি।');
 const uploaded=new Map((files.data||[]).map(x=>[x.product_id,x.original_name]));
 if(profile?.role==='seller'){
  const [payable,payouts]=await Promise.all([db.rpc('get_seller_payable_summary'),db.from('seller_payout_requests').select('id,amount_minor,status,admin_note,transfer_reference,reviewed_at,paid_at,created_at').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(10)]);
  $('sellerPayable').textContent=payable.error?'পাওনার হিসাব পাওয়া যায়নি: '+payable.error.message:'হিসাবে জমা পাওনা: '+money(payable.data?.find(x=>x.currency==='BDT')?.accrued_payable_minor||0)+' · এটি মোট হিসাবভুক্ত পাওনা; খোলা পেআউট অনুরোধ বাদ দিয়ে নতুন অনুরোধের সীমা সার্ভার যাচাই করবে।';
  $('sellerPayoutHistory').innerHTML=payouts.error?'<p>পেআউটের ইতিহাস পড়া যায়নি: '+esc(payouts.error.message)+'</p>':(payouts.data?.length?payouts.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+'</b><p>অবস্থা: '+esc(x.status)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p>'+(x.admin_note?'<p>'+esc(x.admin_note)+'</p>':'')+(x.transfer_reference?'<p>ট্রান্সফার রেফারেন্স: '+esc(x.transfer_reference)+'</p>':'')+(x.reviewed_at?'<p>পর্যালোচনার সময়: '+esc(new Date(x.reviewed_at).toLocaleString('bn-BD'))+'</p>':'')+(x.paid_at?'<p>পরিশোধের সময়: '+esc(new Date(x.paid_at).toLocaleString('bn-BD'))+'</p>':'')+(x.status==='requested'?'<button class="btn" data-cancel-payout="'+x.id+'">অনুরোধ বাতিল</button>':'')+'</article>').join(''):'এখনো কোনো পেআউট অনুরোধ নেই।');
  const sellerOrders=await db.rpc('get_seller_order_items');
  $('sellerOrders').innerHTML=sellerOrders.error?'<p>বিক্রেতার অর্ডার লোড হয়নি: '+esc(sellerOrders.error.message)+'</p>':(sellerOrders.data?.length?sellerOrders.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+'</b><p>'+esc(x.product_title)+' · '+x.quantity+' টি</p><p>আপনার পণ্যের লাইন মোট: '+money(x.line_total_minor)+'</p><p>অর্ডারের অবস্থা: '+esc(x.status)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p><p class="small muted">গ্রাহকের ব্যক্তিগত তথ্য এই বিক্রেতা ভিউতে প্রকাশ করা হয় না।</p></article>').join(''):'আপনার পণ্যের কোনো অর্ডার নেই।');
 } else {$('sellerOrders').replaceChildren();$('sellerPayable').textContent='বিক্রেতা অ্যাকাউন্টে এই হিসাব দেখা যাবে।';$('sellerPayoutHistory').replaceChildren();}

 $('myListings').innerHTML=listings.error?'<p>পণ্যের অবস্থা পড়া যায়নি: '+esc(listings.error.message)+'</p>':(listings.data.length?listings.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>অবস্থা: '+esc(x.status)+' · '+money(x.price_minor)+'</p>'+(x.status==='rejected'&&x.rejection_note?'<p>পর্যালোচনা নোট: '+esc(x.rejection_note)+'</p>':'')+(x.delivery_type==='digital_file'?(uploaded.has(x.id)?'<p>ফাইল সংযুক্ত: '+esc(uploaded.get(x.id))+'</p>':'<p class="small">ডিজিটাল ফাইল আপলোড নিরাপত্তা যাচাই শেষ না হওয়া পর্যন্ত বন্ধ আছে।</p>'):'')+(['draft','rejected'].includes(x.status)?'<details><summary>পণ্য সম্পাদনা করে পুনরায় জমা দিন</summary><div class="formgrid"><label class="field">নাম<input id="edit-title-'+x.id+'" maxlength="160" value="'+esc(x.title)+'"></label><label class="field">ক্যাটাগরি<input id="edit-category-'+x.id+'" maxlength="100" value="'+esc(x.category)+'"></label><label class="field">মূল্য (টাকা)<input id="edit-price-'+x.id+'" type="number" min="0" step="0.01" value="'+(Number(x.price_minor)/100).toFixed(2)+'"></label><label class="field">সংক্ষিপ্ত বিবরণ<textarea id="edit-summary-'+x.id+'" maxlength="500">'+esc(x.summary)+'</textarea></label><label class="field">বিস্তারিত<textarea id="edit-description-'+x.id+'">'+esc(x.description)+'</textarea></label></div><button class="btn primary" data-edit-product="'+x.id+'">পর্যালোচনার জন্য পুনরায় জমা</button></details>':'<p class="small muted">সম্পাদনা কেবল Draft বা প্রত্যাখ্যাত পণ্যের জন্য উপলভ্য।</p>')+'</article>').join(''):'এখনো কোনো পণ্য জমা হয়নি।');
 // Show itemized details for every customer order, including unpaid orders.
 // RLS restricts visible order_items to the owning customer, seller, or admin.
 let itemRows=[];
 const orderIds=(orders.data||[]).map(x=>x.id);
 if(orderIds.length){
  const q=await db.from('order_items').select('order_id,product_id,product_title_snapshot,unit_price_minor,quantity,line_total_minor').in('order_id',orderIds).order('created_at',{ascending:true});
  if(!q.error)itemRows=q.data||[];
  else say('catalogMsg','অর্ডার এসেছে, তবে পণ্যের বিস্তারিত পড়া যায়নি: '+q.error.message);
 }
 const itemsByOrder=new Map();
 for(const item of itemRows){const list=itemsByOrder.get(item.order_id)||[];list.push(item);itemsByOrder.set(item.order_id,list);}
 // Customer timeline RPC is additive and fails closed until its reviewed SQL
 // overlay is released. Admin-only internal notes are never exposed here.
 const timelineResults=orderIds.length
  ?await Promise.all(orderIds.map(async id=>{const r=await db.rpc('get_my_order_timeline',{p_order_id:id});return [id,r.error?[]:(r.data||[])];}))
  :[];
 const timelineByOrder=new Map(timelineResults);
 const orderStatusLabels={pending_payment:'পেমেন্ট অপেক্ষমাণ',paid:'পেমেন্ট যাচাই হয়েছে',processing:'প্রসেসিং',completed:'সম্পন্ন',cancelled:'বাতিল',refunded:'রিফান্ড সম্পন্ন'};
 $('myOrders').innerHTML=orders.error?'<p>অর্ডার পড়া যায়নি: '+esc(orders.error.message)+'</p>':(orders.data?.length?orders.data.map(x=>{
  const items=itemsByOrder.get(x.id)||[];
  const timeline=(timelineByOrder.get(x.id)||[]).filter(ev=>ev.new_status);
  return '<article class="tile"><b>'+esc(x.order_number)+'</b><p>অবস্থা: '+esc(orderStatusLabels[x.status]||x.status)+' · মোট '+money(x.total_minor)+' · '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p>'+
   (items.length?'<div class="stack">'+items.map(i=>'<div class="cart-line"><div><b>'+esc(i.product_title_snapshot)+'</b><div class="small">'+i.quantity+' টি × '+money(i.unit_price_minor)+'</div></div><b>'+money(i.line_total_minor)+'</b></div>').join('')+'</div>':'<p class="small muted">অর্ডারের পণ্যের বিস্তারিত পাওয়া যায়নি।</p>')+
   (timeline.length?'<details><summary>অর্ডারের অগ্রগতি দেখুন</summary>'+timeline.map(ev=>'<p>'+esc(orderStatusLabels[ev.new_status]||ev.new_status)+' · '+esc(new Date(ev.changed_at).toLocaleString('bn-BD'))+'</p>').join('')+'</details>':'')+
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
 // payment_records is Admin-only. The SECURITY DEFINER read model returns
 // only this customer's item lines and their remaining refundable balances.
 const [items,refunds]=await Promise.all([
  db.rpc('get_my_refundable_order_items'),
  db.from('refund_requests').select('id,payment_record_id,order_id,amount_minor,status,review_class,customer_reason,review_reason,created_at').order('created_at',{ascending:false}).limit(20)
 ]);
 if(items.error){$('refundItemSelect').innerHTML='<option value="">রিফান্ডযোগ্য পণ্য লোড হয়নি</option>';say('refundMsg','রিফান্ডযোগ্য পণ্যের তথ্য পাওয়া যায়নি: '+items.error.message);return;}
 if(refunds.error){$('refundItemSelect').innerHTML='<option value="">রিফান্ডের অবস্থা লোড হয়নি</option>';say('refundMsg','রিফান্ডের ইতিহাস পড়া যায়নি: '+refunds.error.message);return;}
 const choices=items.data||[];
 $('refundItemSelect').innerHTML=choices.length
  ?choices.map(x=>'<option value="'+esc(x.order_item_id)+'" data-payment="'+esc(x.payment_record_id)+'" data-remaining="'+Number(x.remaining_minor)+'">'+esc(x.order_number)+' · '+esc(x.product_title)+' · অবশিষ্ট '+money(x.remaining_minor)+(x.review_class==='exception_review'?' · বিশেষ পর্যালোচনা':'')+'</option>').join('')
  :'<option value="">এখন কোনো পণ্য রিফান্ডযোগ্য নয়</option>';
 $('requestRefundBtn').disabled=!choices.length;
 if(!refunds.data?.length){$('myRefundRequests').innerHTML='<p class="small">এখনো কোনো রিফান্ড অনুরোধ নেই।</p>';}
 else{$('myRefundRequests').innerHTML=refunds.data.map(r=>'<article class="tile"><b>'+money(r.amount_minor)+'</b><p>অবস্থা: '+esc(r.status)+' · '+esc(r.review_class==='exception_review'?'বিশেষ পর্যালোচনা':'সাধারণ পর্যালোচনা')+'</p><p>'+esc(r.customer_reason)+'</p>'+(r.review_reason?'<p>অ্যাডমিনের নোট: '+esc(r.review_reason)+'</p>':'')+'<p class="small">'+esc(new Date(r.created_at).toLocaleString('bn-BD'))+'</p></article>').join('');}
}

async function uploadProductFile(productId){
 if(!DIGITAL_FILE_TRANSFER_ENABLED){say('productMsg','নিরাপত্তা যাচাই সম্পূর্ণ না হওয়া পর্যন্ত ডিজিটাল ফাইল আপলোড বন্ধ আছে।');return;}
 const input=$('file-'+productId),file=input?.files?.[0];
 if(!file){say('productMsg','আপলোডের জন্য ফাইল নির্বাচন করুন।');return;}
 if(file.size<1||file.size>52428800){say('productMsg','ফাইলের আকার ৫০ MB-এর মধ্যে হতে হবে।');return;}
 const safeName=file.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'digital-file';
 const previous=await db.from('product_files').select('object_path').eq('product_id',productId).maybeSingle();
 const path=productId+'/'+crypto.randomUUID()+'-'+safeName;
 const {error:uploadError}=await db.storage.from('takiya-product-files').upload(path,file,{upsert:false,contentType:file.type||'application/octet-stream'});
 if(uploadError){say('productMsg','ফাইল আপলোড হয়নি: '+uploadError.message);return;}
 const {error:metaError}=await db.from('product_files').upsert({product_id:productId,object_path:path,original_name:file.name,mime_type:file.type||'application/octet-stream',byte_size:file.size,uploaded_by:user.id},{onConflict:'product_id'});
 if(metaError){await db.storage.from('takiya-product-files').remove([path]);say('productMsg','ফাইলের নিরাপদ রেকর্ড তৈরি হয়নি: '+metaError.message);return;}
 if(previous.data?.object_path){const cleanup=await db.storage.from('takiya-product-files').remove([previous.data.object_path]);if(cleanup.error){say('productMsg','নতুন ফাইল যুক্ত হয়েছে, তবে পুরোনো ফাইল পরিষ্কার হয়নি। অ্যাডমিনকে জানাতে হবে।');await loadAccountActivity();return;}}
 say('productMsg','ফাইল প্রাইভেট স্টোরেজে যুক্ত হয়েছে। অ্যাডমিন এখন পণ্য অনুমোদন করতে পারবেন।');
 await loadAccountActivity();
}
async function downloadProductFile(productId){
 if(!DIGITAL_FILE_TRANSFER_ENABLED){say('catalogMsg','ডিজিটাল ফাইল ডাউনলোড সাময়িকভাবে বন্ধ। নিরাপত্তা ও অনুমতি যাচাই সম্পূর্ণ হলে চালু হবে।');return;}
 const {data,error}=await db.rpc('get_entitled_product_file',{p_product_id:productId});
 if(error||!data?.length){say('catalogMsg','ডাউনলোড অনুমতি পাওয়া যায়নি: '+(error?.message||'ফাইল পাওয়া যায়নি'));return;}
 const {data:signed,error:signedError}=await db.storage.from(data[0].bucket_id).createSignedUrl(data[0].object_path,60);
 if(signedError){say('catalogMsg','নিরাপদ ডাউনলোড লিংক তৈরি হয়নি: '+signedError.message);return;}
 const link=document.createElement('a');link.href=signed.signedUrl;link.target='_blank';link.rel='noopener';link.download=data[0].original_name;document.body.appendChild(link);link.click();link.remove();
}
async function placeOrder(productId){
 if(!user){say('authMsg','অর্ডার তৈরি করতে আগে লগইন করুন।');location.hash='#account';return;}
 if(profile?.role!=='customer'||!profile.is_active){say('catalogMsg','সক্রিয় ক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const items=[{product_id:productId,quantity:1}];
 const {data,error}=await db.rpc('create_order_idempotent',{p_items:items,p_idempotency_key:getOrderCreationKey(items)});
 if(!error)clearOrderCreationKey(items);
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
function renderCart(){
 const host=$('cartItems');let total=0,quantity=0;
 const rows=[...cart.entries()].map(([id,count])=>({product:catalogProducts.find(p=>p.id===id)||cartProducts.get(id),count})).filter(x=>x.product);
 if(!rows.length)host.innerHTML='<p class="small muted">এখনো Cart-এ কোনো পণ্য নেই।</p>';
 else host.innerHTML=rows.map(({product,count})=>{const line=Number(product.price_minor)*count;total+=line;quantity+=count;return '<article class="cart-line"><div><div class="cart-line-title">'+esc(product.title)+'</div><div class="cart-line-price">'+money(product.price_minor)+' × '+count+' = '+money(line)+'</div></div><div class="cart-controls"><button class="btn" type="button" data-cart-dec="'+esc(product.id)+'" aria-label="একটি কমান">−</button><b>'+count+'</b><button class="btn" type="button" data-cart-inc="'+esc(product.id)+'" aria-label="একটি বাড়ান">+</button><button class="btn" type="button" data-cart-remove="'+esc(product.id)+'">বাদ</button></div></article>';}).join('');
 $('cartTotal').textContent=money(total);$('checkoutBtn').disabled=!rows.length;$('clearCartBtn').disabled=!rows.length;
 $('checkoutBtn').textContent=quantity?'অর্ডার তৈরি করুন ('+quantity+'টি)':'অর্ডার তৈরি করুন';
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
const ORDER_CREATE_IDEMPOTENCY_KEY='takiyahub_order_create_v1';
function orderPayloadFingerprint(items){return JSON.stringify([...items].sort((a,b)=>a.product_id.localeCompare(b.product_id)));}
function getOrderCreationKey(items){
 const fingerprint=orderPayloadFingerprint(items);
 try{
  const saved=JSON.parse(sessionStorage.getItem(ORDER_CREATE_IDEMPOTENCY_KEY)||'null');
  if(saved?.fingerprint===fingerprint&&typeof saved.key==='string')return saved.key;
  const key=crypto.randomUUID();
  sessionStorage.setItem(ORDER_CREATE_IDEMPOTENCY_KEY,JSON.stringify({fingerprint,key}));
  return key;
 }catch(_){return crypto.randomUUID();}
}
function clearOrderCreationKey(items){
 try{
  const saved=JSON.parse(sessionStorage.getItem(ORDER_CREATE_IDEMPOTENCY_KEY)||'null');
  if(saved?.fingerprint===orderPayloadFingerprint(items))sessionStorage.removeItem(ORDER_CREATE_IDEMPOTENCY_KEY);
 }catch(_){/* best effort; server idempotency remains authoritative */}
}
async function checkoutCart(){
 if(!user){say('cartMsg','অর্ডার তৈরি করতে আগে লগইন করুন।');location.hash='#account';return;}
 if(profile?.role!=='customer'||profile?.is_active!==true){say('cartMsg','সক্রিয় ক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const items=[...cart.entries()].map(([product_id,quantity])=>({product_id,quantity})).sort((a,b)=>a.product_id.localeCompare(b.product_id));
 if(!items.length)return;
 if(items.length>20){say('cartMsg','একটি অর্ডারে সর্বোচ্চ ২০ ধরনের পণ্য রাখা যাবে। Cart থেকে কিছু পণ্য বাদ দিন।');return;}
 $('checkoutBtn').disabled=true;say('cartMsg','অর্ডার তৈরি হচ্ছে…');
 const idempotencyKey=getOrderCreationKey(items);
 const {data,error}=await db.rpc('create_order_idempotent',{p_items:items,p_idempotency_key:idempotencyKey});
 if(error){say('cartMsg','অর্ডার তৈরি হয়নি: '+error.message+'। একই Cart দিয়ে আবার চেষ্টা করলে একই নিরাপদ Key ব্যবহার হবে।');$('checkoutBtn').disabled=false;return;}
 clearOrderCreationKey(items);
 cart.clear();renderCart();say('cartMsg','অপরিশোধিত অর্ডার তৈরি হয়েছে। পেমেন্ট এখনো চালু হয়নি; অর্ডার নিশ্চিত নয়।');
 await loadAccountActivity();location.hash='#account';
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
 const {error}=await db.from('profiles').update({display_name:displayName,phone:phone||null}).eq('id',user.id);
 say('profileMsg',error?'প্রোফাইল সংরক্ষণ হয়নি: '+error.message:'প্রোফাইল সংরক্ষিত হয়েছে।');
 if(!error){profile.display_name=displayName;profile.phone=phone||null;$('profileText').textContent=displayName+' · ভূমিকা: '+(profile.role||'customer')+' · '+(profile.is_active?'সক্রিয়':'নিষ্ক্রিয়');}
}
async function completePasswordRecovery(){
 const password=$('newPassword').value;
 if(password.length<8){say('recoveryMsg','নতুন পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।');return;}
 const {error}=await db.auth.updateUser({password});
 say('recoveryMsg',error?'পাসওয়ার্ড পরিবর্তন হয়নি: '+error.message:'পাসওয়ার্ড সফলভাবে পরিবর্তিত হয়েছে। এখন নতুন পাসওয়ার্ড দিয়ে লগইন করতে পারবেন।');
 if(!error){recoveryMode=false;$('recoveryPanel').classList.add('hidden');$('newPassword').value='';}
}
async function auth(action){
 const email=$('authEmail').value.trim(),password=$('authPassword').value,name=$('authName').value.trim();
 if(!email){say('authMsg','ইমেইল লিখুন।');return;}
 let r;
 if(action==='signup'){if(password.length<8){say('authMsg','পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।');return;}r=await db.auth.signUp({email,password,options:{data:{display_name:name}}});}
 if(action==='login')r=await db.auth.signInWithPassword({email,password});
 if(action==='reset')r=await db.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname});
 say('authMsg',r.error?'সমস্যা: '+r.error.message:(action==='reset'?'ইমেইল ঠিক থাকলে পাসওয়ার্ড রিসেট লিংক পাঠানো হবে।':'অনুরোধ সম্পন্ন। ইমেইল কনফার্মেশন লাগতে পারে।'));
 await refresh();
}
async function applySeller(){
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
 let applicationId=pendingSellerApplicationId;
 if(!applicationId){
  const existing=await db.from('seller_applications').select('id,business_identifier_type').eq('user_id',user.id).eq('status','pending').order('created_at',{ascending:false}).limit(1).maybeSingle();
  if(existing.error){say('sellerMsg','আগের আবেদন যাচাই করা যায়নি: '+existing.error.message);return;}
  applicationId=existing.data?.id||null;
  if(existing.data?.business_identifier_type)identifierType=existing.data.business_identifier_type;
 }
 if(!applicationId&&!identifierNumber){say('sellerMsg','ব্যবসার নিবন্ধন/পরিচয়পত্র নম্বর লিখুন।');return;}
 if(!applicationId){
  const args={p_legal_name:legalName,p_shop_name:shopName,p_description:sellerDescription,p_contact_phone:contactPhone,p_business_identifier_type:identifierType,p_business_identifier_number:identifierNumber};
  const created=await db.rpc('apply_as_seller',args);
  if(created.error){say('sellerMsg','আবেদন তৈরি হয়নি: '+created.error.message);return;}
  applicationId=created.data;pendingSellerApplicationId=applicationId;
 }
 const safeName=file.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'business-document';
 const path=user.id+'/'+applicationId+'/'+crypto.randomUUID()+'-'+safeName;
 say('sellerMsg','আবেদন তৈরি হয়েছে। গোপনীয় স্টোরেজে কাগজপত্র আপলোড হচ্ছে…');
 const uploaded=await db.storage.from('seller-application-documents').upload(path,file,{upsert:false,contentType:file.type});
 if(uploaded.error){say('sellerMsg','আবেদন সংরক্ষিত আছে, কিন্তু ফাইল আপলোড হয়নি: '+uploaded.error.message+'। একই আবেদন আবার চেষ্টা করতে পারবেন।');return;}
 const meta=await db.from('seller_application_documents').insert({application_id:applicationId,user_id:user.id,document_type:identifierType,object_path:path,original_name:file.name,mime_type:file.type,byte_size:file.size});
 if(meta.error){await db.storage.from('seller-application-documents').remove([path]);say('sellerMsg','ফাইলের যাচাইযোগ্য রেকর্ড তৈরি হয়নি: '+meta.error.message+'। একই আবেদন আবার চেষ্টা করুন।');return;}
 let extraFailures=0;
 for(const extra of extraFiles){
  if(!allowed.includes(extra.type)||extra.size<1||extra.size>10485760){extraFailures++;continue;}
  const extraPath=user.id+'/'+applicationId+'/'+crypto.randomUUID()+'-'+(extra.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'supporting-document');
  const extraUpload=await db.storage.from('seller-application-documents').upload(extraPath,extra,{upsert:false,contentType:extra.type});
  if(extraUpload.error){extraFailures++;continue;}
  const extraMeta=await db.from('seller_application_documents').insert({application_id:applicationId,user_id:user.id,document_type:$('sellerExtraDocType').value,object_path:extraPath,original_name:extra.name,mime_type:extra.type,byte_size:extra.size});
  if(extraMeta.error){await db.storage.from('seller-application-documents').remove([extraPath]);extraFailures++;}
 }
 pendingSellerApplicationId=null;
 $('sellerPrimaryDoc').value='';if($('sellerExtraDocs'))$('sellerExtraDocs').value='';
 say('sellerMsg','ব্যবসায়িক কাগজপত্রসহ আবেদন জমা হয়েছে। Admin যাচাই করে সিদ্ধান্ত দেবেন।'+(extraFailures?' অতিরিক্ত '+extraFailures+'টি ফাইল যুক্ত হয়নি; একই আবেদনে আবার চেষ্টা করুন।':''));
 await loadAccountActivity();
}
async function submitProduct(){
 if(!user||profile?.role!=='seller'||!profile.is_active){say('productMsg','অনুমোদিত সক্রিয় বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const title=$('productTitle').value.trim(),summary=$('productSummary').value.trim(),price=Number($('productPrice').value),deliveryType=$('deliveryType').value;
 if(deliveryType==='digital_file'){say('productMsg','ডিজিটাল ফাইল পণ্য জমা আপাতত বন্ধ। ফাইল আপলোড ও ডেলিভারি নিরাপত্তা পরীক্ষা শেষ হলে চালু হবে।');return;}
 const description=$('productDescription').value.trim(),category=$('productCategory').value.trim(),priceMinor=Math.round(price*100);
 if(title.length<3||title.length>160||summary.length<10||summary.length>500||description.length<20||description.length>10000||category.length<2||category.length>100||!Number.isFinite(price)||price<0||!Number.isSafeInteger(priceMinor)){say('productMsg','নাম ৩–১৬০, ক্যাটাগরি ২–১০০, সংক্ষিপ্ত বিবরণ ১০–৫০০ এবং বিস্তারিত ২০–১০,০০০ অক্ষরের মধ্যে দিন; মূল্যও সঠিক হতে হবে।');return;}
 const payload={seller_id:user.id,title,slug:slug(title),summary,description,category,price_minor:priceMinor,delivery_type:deliveryType,status:'pending_review'};
 const {error}=await db.from('products').insert(payload);say('productMsg',error?'পণ্য জমা হয়নি: '+error.message:'পণ্য পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');if(!error)await loadAccountActivity();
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
 if(query)request=request.ilike('display_name','%'+query+'%');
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
  .select('id,user_id,request_type,status,reason,admin_note,scheduled_for,requested_at')
  .order('requested_at',{ascending:false}).limit(100);
 if(error){host.textContent='অ্যাকাউন্ট অনুরোধ লোড হয়নি: '+error.message;return;}
 host.innerHTML=(data||[]).length?(data||[]).map(x=>'<article class="tile"><b>'+esc(({reactivation:'পুনরায় চালুর অনুরোধ',deletion:'স্থায়ী মুছে ফেলার অনুরোধ',admin_status_change:'Admin অবস্থা পরিবর্তনের ইতিহাস'})[x.request_type]||x.request_type)+'</b><p>User ID: '+esc(x.user_id)+'</p><p>'+esc(x.reason)+'</p><p>অবস্থা: '+esc(x.status)+(x.scheduled_for?' · নির্ধারিত: '+esc(new Date(x.scheduled_for).toLocaleString('bn-BD')):'')+'</p>'+(x.status==='requested'?'<label class="field">Admin সিদ্ধান্তের কারণ<input id="lifecycle-review-reason-'+x.id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><div class="row"><button class="btn primary" data-lifecycle-review="'+x.id+'" data-decision="approve">অনুমোদন</button><button class="btn" data-lifecycle-review="'+x.id+'" data-decision="reject">প্রত্যাখ্যান</button></div>':(x.request_type==='deletion'&&x.status==='approved'?'<button class="btn" data-process-account-deletion="'+x.id+'">নির্ধারিত সময় হলে মুছে ফেলার প্রক্রিয়া চালান</button>':(x.status==='processing'?'<p class="small">মুছে ফেলার কাজ চলমান; ব্যর্থ হলে একই অনুরোধ পুনরায় চালানো যাবে।</p>':'')))+'</article>').join(''):'কোনো অপেক্ষমাণ অ্যাকাউন্ট অনুরোধ নেই।';
}
async function loadQueues(){
 const a=await db.from('seller_applications').select('id,user_id,legal_name,shop_name,description,contact_phone,business_identifier_type,business_identifier_number,created_at').eq('status','pending').order('created_at');
 if(a.error){$('sellerQueue').innerHTML='<p>'+esc(a.error.message)+'</p>';}else{
  const cards=await Promise.all((a.data||[]).map(async x=>{
   const docs=await db.from('seller_application_documents').select('document_type,object_path,original_name,mime_type,byte_size,created_at').eq('application_id',x.id).order('created_at');
   let docHtml=docs.error?'<p>কাগজপত্র লোড হয়নি: '+esc(docs.error.message)+'</p>':(docs.data?.length?'<ul>'+ (await Promise.all(docs.data.map(async d=>{const signed=await db.storage.from('seller-application-documents').createSignedUrl(d.object_path,300);return '<li>'+esc(d.document_type)+' · '+esc(d.original_name)+' · '+Math.ceil(d.byte_size/1024)+' KB '+(signed.error?'(নিরাপদ লিংক তৈরি হয়নি)':'<a target="_blank" rel="noopener" href="'+esc(signed.data.signedUrl)+'">প্রমাণপত্র দেখুন</a>');}))).join('')+'</ul>':'<p class="small">প্রমাণপত্র এখনো নেই—অনুমোদন করা যাবে না।</p>');
   return '<article class="tile"><b>'+esc(x.shop_name)+'</b><p>'+esc(x.legal_name)+' · '+esc(x.contact_phone)+'</p><p>'+esc(x.description)+'</p><p>পরিচয়পত্র: '+esc(x.business_identifier_type||'নেই')+' · নম্বর: '+esc(x.business_identifier_number||'নেই')+'</p><p>আবেদনকারী: '+esc(x.user_id)+'</p>'+docHtml+'<input class="field" id="seller-review-note-'+x.id+'" maxlength="500" placeholder="পর্যালোচনা নোট; প্রত্যাখ্যানে কারণ আবশ্যক"><div class="row"><button class="btn primary" data-seller="'+x.id+'" data-approve="true" '+(!docs.data?.some(d=>d.document_type===x.business_identifier_type)?'disabled':'')+'>অনুমোদন</button><button class="btn" data-seller="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>';
  }));
  $('sellerQueue').innerHTML=cards.join('')||'কোনো অপেক্ষমাণ আবেদন নেই।';
 }
 const p=await db.from('products').select('id,title,summary,description,category,price_minor,delivery_type,created_at,seller_id').eq('status','pending_review').order('created_at');
 $('productQueue').innerHTML=p.error?'<p>'+esc(p.error.message)+'</p>':(p.data.length?p.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>'+esc(x.category)+' · '+(x.delivery_type==='service'?'সেবা':'ডিজিটাল ফাইল')+' · '+money(x.price_minor)+'</p><p>'+esc(x.summary)+'</p><details><summary>পূর্ণ বিবরণ ও জমার তথ্য</summary><p>'+esc(x.description||'বিস্তারিত দেওয়া হয়নি।')+'</p><p class="small">বিক্রেতা ID: '+esc(x.seller_id)+' · জমা: '+esc(new Date(x.created_at).toLocaleString('bn-BD'))+'</p></details><label class="field">পর্যালোচনার নোট<input id="product-review-note-'+x.id+'" maxlength="500" placeholder="প্রত্যাখ্যান করলে কমপক্ষে ৫ অক্ষরের কারণ লিখুন"></label><div class="row"><button class="btn primary" data-product="'+x.id+'" data-approve="true">প্রকাশ অনুমোদন</button><button class="btn" data-product="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ পণ্য নেই।');
 const payouts=await db.from('seller_payout_requests').select('id,seller_id,amount_minor,status,seller_note,admin_note,created_at').in('status',['requested','approved']).order('created_at');
 $('adminPayouts').innerHTML=payouts.error?'<p>'+esc(payouts.error.message)+'</p>':(payouts.data?.length?payouts.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+'</b><p>বিক্রেতা: '+esc(x.seller_id)+' · '+esc(x.status)+'</p>'+(x.seller_note?'<p>'+esc(x.seller_note)+'</p>':'')+'<input class="field" id="payout-note-'+x.id+'" maxlength="500" placeholder="অ্যাডমিন নোট"><div class="row">'+(x.status==='requested'?'<button class="btn primary" data-payout="'+x.id+'" data-action="approve">অনুমোদন</button><button class="btn" data-payout="'+x.id+'" data-action="reject">প্রত্যাখ্যান</button>':(PAYOUT_SETTLEMENT_ENABLED?'<input class="field" id="transfer-ref-'+x.id+'" maxlength="200" placeholder="বাহ্যিক ট্রান্সফার রেফারেন্স"><button class="btn primary" data-payout="'+x.id+'" data-action="mark_paid">বাহ্যিক পেমেন্ট সম্পন্ন—রেকর্ড করুন</button>':'<p class="muted">দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও যাচাই না হওয়া পর্যন্ত পেমেন্ট সম্পন্ন রেকর্ড বন্ধ আছে।</p>'))+'</div></article>').join(''):'কোনো অপেক্ষমাণ পেআউট অনুরোধ নেই।');
 if(PAYMENT_RECONCILIATION_ENABLED){
  $('paymentReconciliationPanel')?.classList.remove('hidden');
  const reconciliation=await db.rpc('get_admin_payment_reconciliation_queue');
  $('adminPaymentReconciliation').innerHTML=reconciliation.error
   ?'<p>পেমেন্ট যাচাই কিউ লোড হয়নি: '+esc(reconciliation.error.message)+'</p>'
   :(reconciliation.data?.length?reconciliation.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+' · '+money(x.amount_minor)+'</b><p>গ্রাহক: '+esc(x.customer_id)+' · Provider: '+esc(x.provider)+' · অর্ডার: '+esc(x.order_status)+'</p>'+(x.checkout_reference?'<p>Checkout reference: '+esc(x.checkout_reference)+'</p>':'')+'<label class="field">অ্যাডমিনের যাচাই নোট<input id="payment-reconcile-reason-'+x.payment_attempt_id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><label class="field">বাহ্যিক Refund evidence (শুধু টাকা ফেরত হলে)<input id="payment-reconcile-evidence-'+x.payment_attempt_id+'" maxlength="200" placeholder="প্রমাণ/রেফারেন্স"></label><div class="row"><button class="btn" data-payment-reconcile="'+x.payment_attempt_id+'" data-resolution="not_captured">টাকা কাটা হয়নি নিশ্চিত</button><button class="btn primary" data-payment-reconcile="'+x.payment_attempt_id+'" data-resolution="externally_refunded">বাহ্যিক Refund নিশ্চিত</button></div></article>').join(''):'কোনো পেমেন্ট reconciliation বাকি নেই।');
 }else{
  $('paymentReconciliationPanel')?.classList.add('hidden');
 }
 if(REFUND_REQUESTS_ENABLED){
 const refunds=await db.from('refund_requests').select('id,order_id,customer_id,payment_record_id,amount_minor,status,review_class,customer_reason,review_reason,approved_by,created_at').in('status',['requested','approved']).order('created_at',{ascending:false}).limit(100);
 const refundOrderIds=(refunds.data||[]).map(x=>x.order_id);
 const refundOrders=refundOrderIds.length?await db.from('orders').select('id,order_number').in('id',refundOrderIds):{data:[],error:null};
 const refundOrderMap=new Map((refundOrders.data||[]).map(x=>[x.id,x.order_number]));
 const refundIds=(refunds.data||[]).map(x=>x.id);
 const allocations=refundIds.length?await db.from('refund_request_items').select('refund_request_id,order_item_id,amount_minor').in('refund_request_id',refundIds):{data:[],error:null};
 const allocatedItemIds=(allocations.data||[]).map(x=>x.order_item_id);
 const allocatedItems=allocatedItemIds.length?await db.from('order_items').select('id,product_title_snapshot').in('id',allocatedItemIds):{data:[],error:null};
 const allocatedTitleMap=new Map((allocatedItems.data||[]).map(x=>[x.id,x.product_title_snapshot]));
 const allocationsByRefund=new Map();
 for(const item of allocations.data||[]){const list=allocationsByRefund.get(item.refund_request_id)||[];list.push(item);allocationsByRefund.set(item.refund_request_id,list);}
 $('adminRefundQueue').innerHTML=refunds.error?'<p>রিফান্ড কিউ লোড হয়নি: '+esc(refunds.error.message)+'</p>':(refunds.data?.length?refunds.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+' · '+esc(refundOrderMap.get(x.order_id)||x.order_id)+'</b><p>গ্রাহক: '+esc(x.customer_id)+' · অবস্থা: '+esc(x.status)+' · '+esc(x.review_class==='exception_review'?'বিশেষ পর্যালোচনা':'সাধারণ পর্যালোচনা')+'</p>'+((allocationsByRefund.get(x.id)||[]).map(a=>'<p>পণ্য: '+esc(allocatedTitleMap.get(a.order_item_id)||'পণ্যের তথ্য নেই')+' · অনুরোধ: '+money(a.amount_minor)+'</p>').join('')||'<p class="small">পণ্যের বরাদ্দ পাওয়া যায়নি।</p>')+'<p>'+esc(x.customer_reason)+'</p>'+(x.review_reason?'<p>পর্যালোচনা: '+esc(x.review_reason)+'</p>':'')+(x.status==='requested'?'<label class="field">অ্যাডমিনের সিদ্ধান্তের কারণ<input id="refund-review-note-'+x.id+'" maxlength="500" placeholder="কমপক্ষে ৫ অক্ষর"></label><div class="row"><button class="btn primary" data-refund-review="'+x.id+'" data-decision="approved">অনুমোদন</button><button class="btn" data-refund-review="'+x.id+'" data-decision="rejected">প্রত্যাখ্যান</button></div>':'<p class="notice">অনুমোদিত। বাহ্যিক পেমেন্ট প্রোভাইডার থেকে Refund সম্পন্ন ও প্রমাণ যাচাই না হওয়া পর্যন্ত completion বন্ধ। দ্বিতীয় আলাদা Admin-কে রেকর্ড করতে হবে।</p><label class="field">Provider reference<input disabled placeholder="Provider integration / confirmation pending"></label><label class="field">Refund proof reference<input disabled placeholder="Verified proof required"></label><button class="btn" disabled>বাহ্যিক Refund সম্পন্ন—রেকর্ড (বন্ধ)</button>')+'</article>').join(''):'কোনো অপেক্ষমাণ রিফান্ড নেই।');
 } else {
  $('adminRefundQueue').closest('.panel')?.classList.add('hidden');
 }
 const o=await db.from('orders').select('id,order_number,customer_id,status,total_minor,created_at').order('created_at',{ascending:false}).limit(50);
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
  if(!confirm('এই অ্যাকাউন্টের বাধ্যবাধকতা আবার যাচাই করে ব্যক্তিগত তথ্য মুছে ফেলার প্রক্রিয়া চালাবেন?'))return;
  const {data,error}=await db.functions.invoke('process-account-deletion',{body:{requestId:b.dataset.processAccountDeletion}});
  say('adminMsg',error?'মুছে ফেলার প্রক্রিয়া সম্পন্ন হয়নি: '+error.message:(data?.success?'অ্যাকাউন্টের Auth soft-delete ও anonymization সম্পন্ন হয়েছে।':'মুছে ফেলার ফলাফল যাচাই করুন।'));
  await loadAdminLifecycleRequests();return;
 }

 if(b.id==='requestRefundBtn'){
  if(!REFUND_REQUESTS_ENABLED){say('refundMsg','Live Database প্রস্তুত ও Release Gate পাস না হওয়া পর্যন্ত Refund request বন্ধ আছে।');return;}
  const selected=$('refundItemSelect').selectedOptions[0];
  const orderItemId=$('refundItemSelect').value;
  const paymentId=selected?.dataset.payment||'';
  const amount=Number($('refundAmount').value);
  const reason=$('refundReason').value.trim();
  const max=Number(selected?.dataset.remaining||0);
  const amountMinor=Math.round(amount*100);
  if(!orderItemId||!paymentId||!Number.isFinite(amount)||amount<=0||!Number.isSafeInteger(amountMinor)||amountMinor>max){say('refundMsg','একটি পণ্য নির্বাচন করে তার অবশিষ্ট সীমার মধ্যে Refund amount লিখুন।');return;}
  if(reason.length<5||reason.length>500){say('refundMsg','Refund-এর কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  const {data,error}=await db.rpc('request_order_refund_items',{p_payment_record_id:paymentId,p_allocations:[{order_item_id:orderItemId,amount_minor:amountMinor}],p_reason:reason});
  say('refundMsg',error?'রিফান্ড অনুরোধ জমা হয়নি: '+error.message:'এই পণ্যের রিফান্ড অনুরোধ জমা হয়েছে। Admin পর্যালোচনা করবেন; এটি টাকা ফেরত পাঠানো নয়।');
  if(!error){$('refundAmount').value='';$('refundReason').value='';await loadAccountActivity();}
  return;
 }
 if(b.dataset.paymentReconcile){
  if(!PAYMENT_RECONCILIATION_ENABLED){say('adminMsg','পেমেন্ট reconciliation-এর Live Release Gate এখনো চালু হয়নি।');return;}
  const id=b.dataset.paymentReconcile;
  const reason=$('payment-reconcile-reason-'+id)?.value.trim()||'';
  const evidence=$('payment-reconcile-evidence-'+id)?.value.trim()||null;
  if(reason.length<5||reason.length>500){say('adminMsg','যাচাইয়ের কারণ ৫ থেকে ৫০০ অক্ষরের মধ্যে লিখুন।');return;}
  if(b.dataset.resolution==='externally_refunded'&&(!evidence||evidence.length<8||evidence.length>200)){say('adminMsg','বাহ্যিক Refund-এর প্রমাণ রেফারেন্স দিন।');return;}
  const {error}=await db.rpc('admin_resolve_payment_attempt_reconciliation',{p_attempt_id:id,p_resolution:b.dataset.resolution,p_reason:reason,p_evidence_reference:evidence});
  say('adminMsg',error?'পেমেন্ট reconciliation সম্পন্ন হয়নি: '+error.message:'পেমেন্ট যাচাইয়ের সিদ্ধান্ত অডিটসহ সংরক্ষিত হয়েছে।');
  return loadQueues();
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
 if(b.id==='saveProfileBtn')return saveProfile();
 if(b.id==='signupBtn')return auth('signup');if(b.id==='loginBtn')return auth('login');if(b.id==='resetBtn')return auth('reset');if(b.id==='saveNewPasswordBtn')return completePasswordRecovery();
 if(b.id==='logoutBtn'){await db.auth.signOut();return refresh();}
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
 if(b.dataset.cancelOrder){const {data,error}=await db.rpc('cancel_unpaid_order',{p_order_id:b.dataset.cancelOrder});say('catalogMsg',error?'বাতিল হয়নি: '+error.message:(data?'অপরিশোধিত অর্ডার বাতিল হয়েছে।':'অর্ডারটি আর বাতিলযোগ্য নয়।'));return loadAccountActivity();}
 if(b.dataset.order){const {error}=await db.rpc('admin_advance_order',{p_order_id:b.dataset.order,p_next_status:b.dataset.next,p_note:$('note-'+b.dataset.order)?.value.trim()||null});say('adminMsg',error?'অর্ডার আপডেট হয়নি: '+error.message:'অর্ডারের অবস্থা আপডেট হয়েছে।');return loadQueues();}
 if(b.dataset.seller){const approve=b.dataset.approve==='true';const note=document.getElementById('seller-review-note-'+b.dataset.seller)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_seller_application',{p_application_id:b.dataset.seller,p_approve:approve,p_note:note});say('adminMsg',error?'বিক্রেতার সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'বিক্রেতার সিদ্ধান্ত সংরক্ষিত।');return loadQueues();}
 if(b.dataset.editProduct){
  const id=b.dataset.editProduct,title=$('edit-title-'+id)?.value.trim()||'',category=$('edit-category-'+id)?.value.trim()||'',summary=$('edit-summary-'+id)?.value.trim()||'',description=$('edit-description-'+id)?.value.trim()||'',price=Number($('edit-price-'+id)?.value);
  const priceMinor=Math.round(price*100);
  if(title.length<3||title.length>160||summary.length<10||summary.length>500||description.length<20||description.length>10000||category.length<2||category.length>100||!Number.isFinite(price)||price<0||!Number.isSafeInteger(priceMinor)){say('productMsg','নাম, ক্যাটাগরি, সংক্ষিপ্ত ও বিস্তারিত বিবরণ এবং সঠিক মূল্য দিন।');return;}
  const {error}=await db.from('products').update({title,slug:slug(title),category,summary,description,price_minor:priceMinor,status:'pending_review'}).eq('id',id).eq('seller_id',user.id).in('status',['draft','rejected']);
  say('productMsg',error?'পণ্য পুনরায় জমা হয়নি: '+error.message:'সম্পাদিত পণ্য আবার Admin পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');
  if(!error)await loadAccountActivity();return;
 }
 if(b.dataset.product){const approve=b.dataset.approve==='true';const note=document.getElementById('product-review-note-'+b.dataset.product)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_product_listing',{p_product_id:b.dataset.product,p_approve:approve,p_note:note});say('adminMsg',error?'পণ্যের সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'পণ্যের সিদ্ধান্ত সংরক্ষিত।');await loadQueues();return loadCatalog();}
});
async function start(){
 if(!cfg.supabaseUrl||!cfg.supabaseAnonKey){$('configNotice').classList.remove('hidden');$('configNotice').textContent='সংযোগ সেটআপ বাকি: config.js-এ সঠিক Supabase Project URL ও public anon/publishable key দিতে হবে। Service-role key কখনো এখানে দেবেন না।';$('catalog').innerHTML='<div class="tile">Supabase সংযোগ কনফিগার না হওয়া পর্যন্ত বাস্তব ক্যাটালগ বন্ধ।</div>';return;}
 if(!window.supabase?.createClient){$('configNotice').classList.remove('hidden');$('configNotice').textContent='Supabase client library লোড হয়নি। ইন্টারনেট সংযোগ পরীক্ষা করুন।';return;}
 db=window.supabase.createClient(cfg.supabaseUrl,cfg.supabaseAnonKey);
 db.auth.onAuthStateChange((event)=>{if(event==='PASSWORD_RECOVERY'){recoveryMode=true;$('recoveryPanel').classList.remove('hidden');}if(event!=='INITIAL_SESSION')setTimeout(()=>refresh().catch(e=>say('authMsg','অ্যাকাউন্ট আপডেট লোড হয়নি: '+e.message)),0);});await refresh();
}
start().catch(e=>{say('authMsg','অ্যাপ চালু হয়নি: '+e.message);});
})();