(()=> {
'use strict';
const cfg=window.TAKIYAHUB_CONFIG||{};
const $=id=>document.getElementById(id);
const say=(id,msg)=>{const el=$(id);if(el)el.textContent=msg||''};
let db=null, user=null, profile=null, recoveryMode=false;
// Fail closed: settlement recording stays disabled until the active database schema
// enforces two-person approval and the isolated release gate has passed.
const PAYOUT_SETTLEMENT_ENABLED = false;
// Digital file transfers remain fail-closed until server-side type/content validation,
// current-state entitlement revocation, and isolated runtime tests pass.
const DIGITAL_FILE_TRANSFER_ENABLED = false;
// Refund UI is implemented but remains fail-closed until the additive refund schema/RPC drafts
// are applied to an isolated target and the complete PostgreSQL Release Gate passes.
const REFUND_UI_ENABLED = false;
const slug=s=>{const base=s.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g,'').replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')||'product';return base+'-'+crypto.randomUUID().slice(0,8);};
const money=n=>new Intl.NumberFormat('bn-BD',{style:'currency',currency:'BDT',maximumFractionDigits:2}).format(n/100);
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
async function refresh(){
 $('adminPanel').classList.add('hidden');
 $('sellerQueue').replaceChildren();$('productQueue').replaceChildren();
 const {data:{session}}=await db.auth.getSession();user=session?.user||null;
 $('userBadge').textContent=user?(user.email||'সাইন ইন'):'অতিথি';
 $('logoutBtn').classList.toggle('hidden',!user);$('authPanel').classList.toggle('hidden',!!user);$('profilePanel').classList.toggle('hidden',!user);$('recoveryPanel').classList.toggle('hidden',!recoveryMode);
 profile=null;
 $('accountActivity').classList.add('hidden');
 if(user){const r=await db.from('profiles').select('display_name,role,is_active').eq('id',user.id).maybeSingle();if(r.error){say('authMsg','প্রোফাইল পড়া যায়নি: '+r.error.message);}else{profile=r.data;$('profileText').textContent=(profile?.display_name||user.email)+' · ভূমিকা: '+(profile?.role||'customer')+' · '+(profile?.is_active?'সক্রিয়':'নিষ্ক্রিয়'); $('adminPanel').classList.toggle('hidden',profile?.role!=='admin'||!profile?.is_active);await loadAccountActivity();}}
 await loadCatalog();if(profile?.role==='admin'&&profile.is_active)await loadQueues();
}
async function loadAccountActivity(){
 $('accountActivity').classList.remove('hidden');
 const [applications,listings,files,orders]=await Promise.all([
  db.from('seller_applications').select('shop_name,status,review_note,created_at').eq('user_id',user.id).order('created_at',{ascending:false}).limit(5),
  db.from('products').select('id,title,status,rejection_note,price_minor,delivery_type').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(20),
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
  $('sellerOrders').innerHTML=sellerOrders.error?'<p>বিক্রেতার অর্ডার লোড হয়নি: '+esc(sellerOrders.error.message)+'</p>':(sellerOrders.data?.length?sellerOrders.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+'</b><p>'+esc(x.product_title)+' · '+x.quantity+' টি · '+money(x.line_total_minor)+'</p><p>অর্ডারের অবস্থা: '+esc(x.status)+'</p></article>').join(''):'আপনার পণ্যের কোনো অর্ডার নেই।');
 } else {$('sellerOrders').replaceChildren();$('sellerPayable').textContent='বিক্রেতা অ্যাকাউন্টে এই হিসাব দেখা যাবে।';$('sellerPayoutHistory').replaceChildren();}

 $('myListings').innerHTML=listings.error?'<p>পণ্যের অবস্থা পড়া যায়নি: '+esc(listings.error.message)+'</p>':(listings.data.length?listings.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>অবস্থা: '+esc(x.status)+' · '+money(x.price_minor)+'</p>'+(x.rejection_note?'<p>'+esc(x.rejection_note)+'</p>':'')+(x.delivery_type==='digital_file'?(uploaded.has(x.id)?'<p>ফাইল সংযুক্ত: '+esc(uploaded.get(x.id))+'</p>':'<p class="small">ডিজিটাল ফাইল আপলোড নিরাপত্তা যাচাই শেষ না হওয়া পর্যন্ত বন্ধ আছে।</p>'):'')+'</article>').join(''):'এখনো কোনো পণ্য জমা হয়নি।');
 let itemRows=[];
 const paidIds=(orders.data||[]).filter(x=>['paid','processing','completed'].includes(x.status)).map(x=>x.id);
 if(paidIds.length){const q=await db.from('order_items').select('id,order_id,product_id,product_title_snapshot,quantity,line_total_minor').in('order_id',paidIds);if(!q.error)itemRows=q.data||[];}
 const itemsByOrder=new Map();
 for(const item of itemRows){const list=itemsByOrder.get(item.order_id)||[];list.push(item);itemsByOrder.set(item.order_id,list);}
 let refundByOrder=new Map();
 if(REFUND_UI_ENABLED&&paidIds.length){
  const rr=await db.from('refund_requests').select('id,order_id,amount_minor,status,reason,admin_note,created_at').in('order_id',paidIds).order('created_at',{ascending:false});
  if(!rr.error){for(const r of rr.data||[]){const list=refundByOrder.get(r.order_id)||[];list.push(r);refundByOrder.set(r.order_id,list);}}
 }
 $('myOrders').innerHTML=orders.error?'<p>অর্ডার পড়া যায়নি: '+esc(orders.error.message)+'</p>':(orders.data?.length?orders.data.map(x=>{
  const orderItems=itemsByOrder.get(x.id)||[], refunds=refundByOrder.get(x.id)||[];
  const history=REFUND_UI_ENABLED?refunds.map(r=>'<article class="tile"><b>Refund '+esc(r.status)+'</b><p>'+money(r.amount_minor)+' · '+esc(new Date(r.created_at).toLocaleString('bn-BD'))+'</p><p>'+esc(r.reason)+'</p>'+(r.admin_note?'<p>'+esc(r.admin_note)+'</p>':'')+(r.status==='requested'?'<button class="btn" data-customer-cancel-refund="'+r.id+'">আবেদন বাতিল</button>':'')+'</article>').join(''):'';
  const form=REFUND_UI_ENABLED&&['paid','processing','completed'].includes(x.status)?'<div class="stack"><b>Refund আবেদন</b>'+orderItems.map(i=>'<label class="field">'+esc(i.product_title_snapshot)+' · সর্বোচ্চ '+money(i.line_total_minor)+'<input class="field" type="number" min="0" max="'+(i.line_total_minor/100).toFixed(2)+'" step="0.01" data-refund-line="'+i.id+'" placeholder="ফেরত চাওয়া টাকা"></label>').join('')+'<label class="field">কারণ<textarea id="refund-reason-'+x.id+'" maxlength="1000" placeholder="কমপক্ষে ৫ অক্ষরে কারণ লিখুন"></textarea></label><button class="btn" data-request-refund="'+x.id+'">Refund আবেদন জমা</button></div>':'';
  return '<article class="tile"><b>'+esc(x.order_number)+'</b><p>অবস্থা: '+esc(x.status)+' · '+money(x.total_minor)+'</p>'+(x.status==='pending_payment'?'<button class="btn" data-cancel-order="'+x.id+'">অপরিশোধিত অর্ডার বাতিল</button>':'')+orderItems.map(i=>'<p>'+esc(i.product_title_snapshot)+' · '+i.quantity+' টি · '+money(i.line_total_minor)+'</p>').join('')+(REFUND_UI_ENABLED?form+history:'<p class="small">Refund সুবিধা ডেটাবেস Release Gate পাসের অপেক্ষায় বন্ধ আছে।</p>')+'</article>';
 }).join(''):'এখনো কোনো অর্ডার নেই।');
}
async function uploadProductFile(productId){
 if(!DIGITAL_FILE_TRANSFER_ENABLED){say('productMsg','নিরাপত্তা যাচাই সম্পূর্ণ না হওয়া পর্যন্ত ডিজিটাল ফাইল আপলোড বন্ধ আছে।');return;}
 const input=$('file-'+productId),file=input?.files?.[0];
 if(!file){say('productMsg','আপলোডের জন্য ফাইল নির্বাচন করুন।');return;}
 if(file.size<1||file.size>52428800){say('productMsg','ফাইলের আকার ৫০ MB-এর মধ্যে হতে হবে।');return;}
 const safeName=file.name.normalize('NFKC').replace(/[^a-zA-Z0-9._-]+/g,'_').slice(-100)||'digital-file';
 const previous=await db.from('product_files').select('object_path').eq('product_id',productId).maybeSingle();
 const path=productId+'/deliverables/'+crypto.randomUUID()+'-'+safeName;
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
 const {data,error}=await db.rpc('create_order',{p_items:[{product_id:productId,quantity:1}]});
 say('catalogMsg',error?'অর্ডার তৈরি হয়নি: '+error.message:'অপরিশোধিত অর্ডার তৈরি হয়েছে। পেমেন্ট এখনো চালু হয়নি; অর্ডার নিশ্চিত নয়।');
 if(!error){await loadAccountActivity();location.hash='#account';}
}
async function loadCatalog(){
 const host=$('catalog');const {data,error}=await db.from('products').select('id,title,summary,category,price_minor,currency,delivery_type').eq('status','published').order('published_at',{ascending:false}).limit(60);
 if(error){host.innerHTML='<div class="tile">ক্যাটালগ লোড হয়নি। ডেটাবেস migration ও RLS যাচাই করুন।</div>';say('catalogMsg',error.message);return;}
 if(!data?.length){host.innerHTML='<div class="tile muted">এখনো কোনো অনুমোদিত পণ্য প্রকাশিত হয়নি।</div>';return;}
 host.innerHTML=data.map(p=>'<article class="tile product"><span class="small">'+esc(p.category)+'</span><h3>'+esc(p.title)+'</h3><p class="muted">'+esc(p.summary)+'</p><div class="price">'+money(p.price_minor)+'</div><span class="small">'+(p.delivery_type==='service'?'সেবা':'ডিজিটাল পণ্য')+'</span><button class="btn primary" data-buy-product="'+p.id+'">অর্ডার অনুরোধ তৈরি</button></article>').join('');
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
 const identifierType=$('businessIdentifierType').value,identifierNumber=$('businessIdentifierNumber').value.trim();
 if(!identifierType||identifierNumber.length<3){say('sellerMsg','ব্যবসার পরিচয়পত্রের ধরন ও নম্বর সঠিকভাবে দিন।');return;}
 const args={p_legal_name:$('legalName').value.trim(),p_shop_name:$('shopName').value.trim(),p_description:$('sellerDesc').value.trim(),p_contact_phone:$('sellerPhone').value.trim(),p_business_identifier_type:identifierType,p_business_identifier_number:identifierNumber};
 const {data,error}=await db.rpc('apply_as_seller',args);say('sellerMsg',error?'আবেদন ব্যর্থ: '+error.message:'আবেদন জমা হয়েছে। আবেদন আইডি: '+data);if(!error)await loadAccountActivity();
}
async function submitProduct(){
 if(!user||profile?.role!=='seller'||!profile.is_active){say('productMsg','অনুমোদিত সক্রিয় বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const title=$('productTitle').value.trim(),summary=$('productSummary').value.trim(),price=Number($('productPrice').value),deliveryType=$('deliveryType').value;
 if(deliveryType==='digital_file'){say('productMsg','ডিজিটাল ফাইল পণ্য জমা আপাতত বন্ধ। ফাইল আপলোড ও ডেলিভারি নিরাপত্তা পরীক্ষা শেষ হলে চালু হবে।');return;}
 if(title.length<3||summary.length<10||!Number.isFinite(price)||price<0){say('productMsg','নাম, ১০ অক্ষরের বিবরণ এবং সঠিক মূল্য দিন।');return;}
 const payload={seller_id:user.id,title,slug:slug(title),summary,description:$('productDescription').value,category:$('productCategory').value.trim(),price_minor:Math.round(price*100),delivery_type:deliveryType,status:'pending_review'};
 const {error}=await db.from('products').insert(payload);say('productMsg',error?'পণ্য জমা হয়নি: '+error.message:'পণ্য পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');if(!error)await loadAccountActivity();
}
async function loadAdminRefundQueue(){
 const host=$('adminRefundQueue');
 const q=await db.from('refund_requests').select('id,order_id,customer_id,amount_minor,status,reason,admin_note,created_at,provider_refund_reference,failure_reason').order('created_at',{ascending:false}).limit(100);
 if(q.error){host.innerHTML='<p>Refund queue পড়া যায়নি: '+esc(q.error.message)+'</p>';return;}
 if(!q.data?.length){host.innerHTML='<p>কোনো Refund আবেদন নেই।</p>';return;}
 const ids=q.data.map(x=>x.id), lines=await db.from('refund_request_lines').select('refund_request_id,order_item_id,seller_id,gross_refund_minor').in('refund_request_id',ids);
 const map=new Map();for(const l of lines.data||[]){const xs=map.get(l.refund_request_id)||[];xs.push(l);map.set(l.refund_request_id,xs);}
 host.innerHTML=q.data.map(r=>{
  const ls=(map.get(r.id)||[]).map(l=>'<p>Order item '+esc(l.order_item_id)+' · Seller '+esc(l.seller_id)+' · '+money(l.gross_refund_minor)+'</p>').join('');
  let actions='';
  if(r.status==='requested')actions='<button class="btn primary" data-admin-refund="'+r.id+'" data-action="approve">অনুমোদন</button><button class="btn" data-admin-refund="'+r.id+'" data-action="reject">প্রত্যাখ্যান</button>';
  if(r.status==='approved')actions='<button class="btn primary" data-admin-refund="'+r.id+'" data-action="processing">Provider processing শুরু</button><button class="btn" data-admin-refund="'+r.id+'" data-action="cancel">বাতিল</button>';
  if(r.status==='processing')actions='<label class="field">বাহ্যিক Refund reference<input class="field" id="refund-ref-'+r.id+'" maxlength="200"></label><label class="field">প্রমাণ / রসিদ নোট<textarea id="refund-proof-'+r.id+'" maxlength="1000"></textarea></label><button class="btn primary" data-admin-refund="'+r.id+'" data-action="complete">বাহ্যিক Refund সম্পন্ন রেকর্ড</button><button class="btn" data-admin-refund="'+r.id+'" data-action="failed">ব্যর্থ হিসেবে চিহ্নিত</button>';
  return '<article class="tile"><b>'+money(r.amount_minor)+' · '+esc(r.status)+'</b><p>Order: '+esc(r.order_id)+' · Customer: '+esc(r.customer_id)+'</p><p>'+esc(r.reason)+'</p>'+ls+(r.admin_note?'<p>'+esc(r.admin_note)+'</p>':'')+(r.failure_reason?'<p>ব্যর্থতার কারণ: '+esc(r.failure_reason)+'</p>':'')+(r.provider_refund_reference?'<p>Provider reference: '+esc(r.provider_refund_reference)+'</p>':'')+'<label class="field">অ্যাডমিন নোট<input class="field" id="refund-admin-note-'+r.id+'" maxlength="1000"></label><div class="row">'+actions+'</div></article>';
 }).join('');
}
async function loadQueues(){
 if(REFUND_UI_ENABLED) await loadAdminRefundQueue(); else $('adminRefundQueue').innerHTML='<p class="muted">Refund controls নিরাপত্তার জন্য বন্ধ—ডেটাবেস migration ও পূর্ণ PostgreSQL Release Gate বাকি।</p>';
 const a=await db.from('seller_applications').select('id,legal_name,shop_name,description,contact_phone,created_at').eq('status','pending').order('created_at');
 $('sellerQueue').innerHTML=a.error?'<p>'+esc(a.error.message)+'</p>':(a.data.length?a.data.map(x=>'<article class="tile"><b>'+esc(x.shop_name)+'</b><p>'+esc(x.legal_name)+' · '+esc(x.contact_phone)+'</p><p>'+esc(x.description)+'</p><input class="field" id="seller-review-note-'+x.id+'" maxlength="500" placeholder="পর্যালোচনা নোট; প্রত্যাখ্যানে কারণ আবশ্যক"><div class="row"><button class="btn primary" data-seller="'+x.id+'" data-approve="true">অনুমোদন</button><button class="btn" data-seller="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ আবেদন নেই।');
 const p=await db.from('products').select('id,title,summary,category,price_minor').eq('status','pending_review').order('created_at');
 $('productQueue').innerHTML=p.error?'<p>'+esc(p.error.message)+'</p>':(p.data.length?p.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>'+esc(x.category)+' · '+money(x.price_minor)+'</p><p>'+esc(x.summary)+'</p><input class="field" id="product-review-note-'+x.id+'" maxlength="500" placeholder="পর্যালোচনা নোট; প্রত্যাখ্যানে কারণ আবশ্যক"><div class="row"><button class="btn primary" data-product="'+x.id+'" data-approve="true">প্রকাশ অনুমোদন</button><button class="btn" data-product="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ পণ্য নেই।');
 const payouts=await db.from('seller_payout_requests').select('id,seller_id,amount_minor,status,seller_note,admin_note,created_at').in('status',['requested','approved']).order('created_at');
 $('adminPayouts').innerHTML=payouts.error?'<p>'+esc(payouts.error.message)+'</p>':(payouts.data?.length?payouts.data.map(x=>'<article class="tile"><b>'+money(x.amount_minor)+'</b><p>বিক্রেতা: '+esc(x.seller_id)+' · '+esc(x.status)+'</p>'+(x.seller_note?'<p>'+esc(x.seller_note)+'</p>':'')+'<input class="field" id="payout-note-'+x.id+'" maxlength="500" placeholder="অ্যাডমিন নোট"><div class="row">'+(x.status==='requested'?'<button class="btn primary" data-payout="'+x.id+'" data-action="approve">অনুমোদন</button><button class="btn" data-payout="'+x.id+'" data-action="reject">প্রত্যাখ্যান</button>':(PAYOUT_SETTLEMENT_ENABLED?'<input class="field" id="transfer-ref-'+x.id+'" maxlength="200" placeholder="বাহ্যিক ট্রান্সফার রেফারেন্স"><button class="btn primary" data-payout="'+x.id+'" data-action="mark_paid">বাহ্যিক পেমেন্ট সম্পন্ন—রেকর্ড করুন</button>':'<p class="muted">দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও যাচাই না হওয়া পর্যন্ত পেমেন্ট সম্পন্ন রেকর্ড বন্ধ আছে।</p>'))+'</div></article>').join(''):'কোনো অপেক্ষমাণ পেআউট অনুরোধ নেই।');
 const o=await db.from('orders').select('id,order_number,status,total_minor,created_at').order('created_at',{ascending:false}).limit(50);
 const orderIds=(o.data||[]).map(x=>x.id);
 const events=orderIds.length?await db.from('order_status_events').select('order_id,old_status,new_status,note,changed_at').in('order_id',orderIds).order('changed_at',{ascending:false}).limit(150):{data:[],error:null};
 const history=new Map();
 for(const ev of events.data||[]){const list=history.get(ev.order_id)||[];list.push(ev);history.set(ev.order_id,list);}
 $('adminOrders').innerHTML=o.error?'<p>'+esc(o.error.message)+'</p>':(o.data.length?o.data.map(x=>'<article class="tile"><b>'+esc(x.order_number)+'</b><p>'+esc(x.status)+' · '+money(x.total_minor)+'</p><input class="field" id="note-'+x.id+'" maxlength="500" placeholder="অর্ডার নোট (ঐচ্ছিক)">'+(x.status==='paid'?'<button class="btn primary" data-order="'+x.id+'" data-next="processing">প্রসেসিং শুরু</button><button class="btn" data-order="'+x.id+'" data-next="completed">সম্পন্ন</button>':x.status==='processing'?'<button class="btn primary" data-order="'+x.id+'" data-next="completed">সম্পন্ন</button>':'')+((history.get(x.id)||[]).length?'<details><summary>অবস্থার ইতিহাস</summary>'+(history.get(x.id)||[]).map(ev=>'<p>'+esc(ev.old_status||'শুরু')+' → '+esc(ev.new_status)+' · '+esc(new Date(ev.changed_at).toLocaleString('bn-BD'))+(ev.note?' · '+esc(ev.note):'')+'</p>').join('')+'</details>':'')+'</article>').join(''):'এখনো কোনো অর্ডার নেই।');
}
document.addEventListener('input',e=>{
 if(e.target.matches('[data-refund-line], [id^="refund-reason-"]')){
  const card=e.target.closest('.tile');const submit=card?.querySelector('[data-request-refund]');if(submit)delete submit.dataset.idempotencyKey;
 }
});
document.addEventListener('click',async e=>{
 const b=e.target.closest('button');if(!b)return;
 if(b.id==='requestPayoutBtn'){
  const amount=Number($('payoutAmount').value);
  if(!Number.isFinite(amount)||amount<=0){say('authMsg','সঠিক পেআউটের পরিমাণ লিখুন।');return;}
  const minor=Math.round(amount*100);
  const {data,error}=await db.rpc('request_seller_payout',{p_amount_minor:minor,p_seller_note:$('payoutNote').value.trim()||null});
  say('authMsg',error?'পেআউট অনুরোধ জমা হয়নি: '+error.message:'পেআউট অনুরোধ জমা হয়েছে। অ্যাডমিন যাচাই করবেন; এটি টাকা পাঠানো নয়।');
  if(!error){$('payoutAmount').value='';$('payoutNote').value='';await loadAccountActivity();}return;
 }
 if(b.dataset.cancelPayout){const {data,error}=await db.rpc('cancel_seller_payout_request',{p_request_id:b.dataset.cancelPayout});say('authMsg',error?'অনুরোধ বাতিল হয়নি: '+error.message:(data?'পেআউট অনুরোধ বাতিল হয়েছে।':'অনুরোধটি আর বাতিলযোগ্য নয়।'));return loadAccountActivity();}
 if(b.dataset.requestRefund){
  if(!REFUND_UI_ENABLED){say('refundCustomerMsg','Refund সিস্টেম এখনো নিরাপত্তা Release Gate পাস করেনি।');return;}
  const orderId=b.dataset.requestRefund,reason=$('refund-reason-'+orderId)?.value.trim()||'';
  const fields=[...document.querySelectorAll('[data-refund-line]')];
  const lines=fields.filter(x=>x.closest('.tile')?.querySelector('[data-request-refund="'+orderId+'"]')).map(x=>({order_item_id:x.dataset.refundLine,gross_refund_minor:Math.round(Number(x.value||0)*100)})).filter(x=>x.gross_refund_minor>0);
  if(reason.length<5||!lines.length){say('refundCustomerMsg','কমপক্ষে ৫ অক্ষরের কারণ এবং অন্তত একটি Refund পরিমাণ লিখুন।');return;}
  const key=b.dataset.idempotencyKey||(b.dataset.idempotencyKey=crypto.randomUUID());
  b.disabled=true;const {data,error}=await db.rpc('request_order_refund',{p_order_id:orderId,p_lines:lines,p_reason:reason,p_idempotency_key:key});b.disabled=false;
  say('refundCustomerMsg',error?'Refund আবেদন হয়নি: '+error.message:'Refund আবেদন জমা হয়েছে। এটি টাকা ফেরত সম্পন্ন হওয়ার নিশ্চয়তা নয়।');
  if(!error)await loadAccountActivity();return;
 }
 if(b.dataset.customerCancelRefund){
  if(!REFUND_UI_ENABLED)return;
  const reason=prompt('Refund আবেদন বাতিলের কারণ লিখুন (কমপক্ষে ৫ অক্ষর):');if(!reason||reason.trim().length<5)return;
  const {error}=await db.rpc('customer_cancel_refund_request',{p_refund_request_id:b.dataset.customerCancelRefund,p_reason:reason.trim()});
  say('refundCustomerMsg',error?'Refund আবেদন বাতিল হয়নি: '+error.message:'Refund আবেদন বাতিল হয়েছে।');await loadAccountActivity();return;
 }
 if(b.dataset.adminRefund){
  if(!REFUND_UI_ENABLED)return;
  const id=b.dataset.adminRefund,action=b.dataset.action,note=$('refund-admin-note-'+id)?.value.trim()||null;
  let rpc,args;
  if(action==='approve'||action==='reject'){rpc='admin_review_refund_request';args={p_refund_request_id:id,p_action:action,p_admin_note:note};}
  else if(action==='processing'){rpc='admin_mark_refund_processing';args={p_refund_request_id:id,p_admin_note:note};}
  else if(action==='failed'){const reason=prompt('ব্যর্থতার কারণ (কমপক্ষে ৫ অক্ষর):');if(!reason||reason.trim().length<5)return;rpc='admin_mark_refund_failed';args={p_refund_request_id:id,p_failure_reason:reason.trim()};}
  else if(action==='cancel'){const reason=prompt('বাতিলের কারণ লিখুন। আগে নিশ্চিত করুন provider-এ টাকা পাঠানো শুরু হয়নি:');if(!reason||reason.trim().length<5)return;if(!confirm('আপনি কি নিশ্চিত যে provider settlement শুরু হয়নি?'))return;rpc='admin_cancel_refund_request';args={p_refund_request_id:id,p_admin_reason:reason.trim()};}
  else if(action==='complete'){const ref=$('refund-ref-'+id)?.value.trim()||'',proof=$('refund-proof-'+id)?.value.trim()||'';if(ref.length<4||proof.length<5){say('adminRefundMsg','বাহ্যিক Refund reference (৪+) ও প্রমাণ নোট (৫+) আবশ্যক।');return;}if(!confirm('বাহ্যিক provider-এ টাকা ফেরত সম্পন্ন হয়েছে এবং প্রমাণ যাচাই করেছেন?'))return;rpc='admin_complete_refund_request';args={p_refund_request_id:id,p_provider_refund_reference:ref,p_provider_proof_note:proof};}
  const {error}=await db.rpc(rpc,args);say('adminRefundMsg',error?'Refund আপডেট হয়নি: '+error.message:'Refund অবস্থা আপডেট হয়েছে।');await loadAdminRefundQueue();await loadAccountActivity();return;
 }
 if(b.dataset.payout){const id=b.dataset.payout,action=b.dataset.action;if(action==='mark_paid'&&!PAYOUT_SETTLEMENT_ENABLED){say('adminMsg','দুই-ব্যক্তির অনুমোদন ব্যবস্থা সক্রিয় ও Release Gate যাচাই না হওয়া পর্যন্ত পেআউট settlement বন্ধ আছে।');return;}const {error}=await db.rpc('admin_review_seller_payout',{p_request_id:id,p_action:action,p_admin_note:$('payout-note-'+id)?.value.trim()||null,p_transfer_reference:$('transfer-ref-'+id)?.value.trim()||null});say('adminMsg',error?'পেআউট আপডেট হয়নি: '+error.message:(action==='mark_paid'?'বাহ্যিক ট্রান্সফার রেফারেন্সসহ পেআউট হিসাব পোস্ট হয়েছে।':'পেআউট অনুরোধ আপডেট হয়েছে।'));return loadQueues();}
 if(b.id==='signupBtn')return auth('signup');if(b.id==='loginBtn')return auth('login');if(b.id==='resetBtn')return auth('reset');if(b.id==='saveNewPasswordBtn')return completePasswordRecovery();
 if(b.id==='logoutBtn'){await db.auth.signOut();return refresh();}
 if(b.id==='applySellerBtn')return applySeller();if(b.id==='submitProductBtn')return submitProduct();
 if(b.dataset.uploadProduct)return uploadProductFile(b.dataset.uploadProduct);
 if(b.dataset.downloadProduct)return downloadProductFile(b.dataset.downloadProduct);
 if(b.dataset.buyProduct)return placeOrder(b.dataset.buyProduct);
 if(b.dataset.cancelOrder){const {data,error}=await db.rpc('cancel_unpaid_order',{p_order_id:b.dataset.cancelOrder});say('catalogMsg',error?'বাতিল হয়নি: '+error.message:(data?'অপরিশোধিত অর্ডার বাতিল হয়েছে।':'অর্ডারটি আর বাতিলযোগ্য নয়।'));return loadAccountActivity();}
 if(b.dataset.order){const {error}=await db.rpc('admin_advance_order',{p_order_id:b.dataset.order,p_next_status:b.dataset.next,p_note:$('note-'+b.dataset.order)?.value.trim()||null});say('adminMsg',error?'অর্ডার আপডেট হয়নি: '+error.message:'অর্ডারের অবস্থা আপডেট হয়েছে।');return loadQueues();}
 if(b.dataset.seller){const approve=b.dataset.approve==='true';const note=document.getElementById('seller-review-note-'+b.dataset.seller)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_seller_application',{p_application_id:b.dataset.seller,p_approve:approve,p_note:note});say('adminMsg',error?'বিক্রেতার সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'বিক্রেতার সিদ্ধান্ত সংরক্ষিত।');return loadQueues();}
 if(b.dataset.product){const approve=b.dataset.approve==='true';const note=document.getElementById('product-review-note-'+b.dataset.product)?.value.trim()||null;if(!approve&&(!note||note.length<5)){say('adminMsg','প্রত্যাখ্যানের কারণ কমপক্ষে ৫ অক্ষরের লিখুন।');return;}const {error}=await db.rpc('review_product_listing',{p_product_id:b.dataset.product,p_approve:approve,p_note:note});say('adminMsg',error?'পণ্যের সিদ্ধান্ত সংরক্ষণ হয়নি: '+error.message:'পণ্যের সিদ্ধান্ত সংরক্ষিত।');await loadQueues();return loadCatalog();}
});
async function start(){
 if(!cfg.supabaseUrl||!cfg.supabaseAnonKey){$('configNotice').classList.remove('hidden');$('configNotice').textContent='সংযোগ সেটআপ বাকি: config.js-এ সঠিক Supabase Project URL ও public anon/publishable key দিতে হবে। Service-role key কখনো এখানে দেবেন না।';$('catalog').innerHTML='<div class="tile">Supabase সংযোগ কনফিগার না হওয়া পর্যন্ত বাস্তব ক্যাটালগ বন্ধ।</div>';return;}
 if(!window.supabase?.createClient){$('configNotice').classList.remove('hidden');$('configNotice').textContent='Supabase client library লোড হয়নি। ইন্টারনেট সংযোগ পরীক্ষা করুন।';return;}
 db=window.supabase.createClient(cfg.supabaseUrl,cfg.supabaseAnonKey);
 db.auth.onAuthStateChange((event)=>{if(event==='PASSWORD_RECOVERY'){recoveryMode=true;$('recoveryPanel').classList.remove('hidden');}setTimeout(refresh,0);});await refresh();
}
start().catch(e=>{say('authMsg','অ্যাপ চালু হয়নি: '+e.message);});
})();