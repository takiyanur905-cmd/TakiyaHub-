(()=> {
'use strict';
const cfg=window.TAKIYAHUB_CONFIG||{};
const $=id=>document.getElementById(id);
const say=(id,msg)=>{const el=$(id);if(el)el.textContent=msg||''};
let db=null, user=null, profile=null;
const slug=s=>s.toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-|-$/g,'')+'-'+crypto.randomUUID().slice(0,8);
const money=n=>new Intl.NumberFormat('bn-BD',{style:'currency',currency:'BDT',maximumFractionDigits:2}).format(n/100);
function esc(s){return String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}
async function refresh(){
 $('adminPanel').classList.add('hidden');
 $('sellerQueue').replaceChildren();$('productQueue').replaceChildren();
 const {data:{session}}=await db.auth.getSession();user=session?.user||null;
 $('userBadge').textContent=user?(user.email||'সাইন ইন'):'অতিথি';
 $('logoutBtn').classList.toggle('hidden',!user);$('authPanel').classList.toggle('hidden',!!user);$('profilePanel').classList.toggle('hidden',!user);
 profile=null;
 $('accountActivity').classList.add('hidden');
 if(user){const r=await db.from('profiles').select('display_name,role,is_active').eq('id',user.id).maybeSingle();if(r.error){say('authMsg','প্রোফাইল পড়া যায়নি: '+r.error.message);}else{profile=r.data;$('profileText').textContent=(profile?.display_name||user.email)+' · ভূমিকা: '+(profile?.role||'customer')+' · '+(profile?.is_active?'সক্রিয়':'নিষ্ক্রিয়'); $('adminPanel').classList.toggle('hidden',profile?.role!=='admin'||!profile?.is_active);await loadAccountActivity();}}
 await loadCatalog();if(profile?.role==='admin'&&profile.is_active)await loadQueues();
}
async function loadAccountActivity(){
 $('accountActivity').classList.remove('hidden');
 const [applications,listings]=await Promise.all([
  db.from('seller_applications').select('shop_name,status,review_note,created_at').eq('user_id',user.id).order('created_at',{ascending:false}).limit(5),
  db.from('products').select('id,title,status,rejection_note,price_minor').eq('seller_id',user.id).order('created_at',{ascending:false}).limit(20)
 ]);
 $('mySellerStatus').innerHTML=applications.error?'<p>আবেদনের অবস্থা পড়া যায়নি: '+esc(applications.error.message)+'</p>':(applications.data.length?applications.data.map(x=>'<article class="tile"><b>'+esc(x.shop_name)+'</b><p>অবস্থা: '+esc(x.status)+'</p>'+(x.review_note?'<p>'+esc(x.review_note)+'</p>':'')+'</article>').join(''):'এখনো কোনো বিক্রেতা আবেদন জমা হয়নি।');
 $('myListings').innerHTML=listings.error?'<p>পণ্যের অবস্থা পড়া যায়নি: '+esc(listings.error.message)+'</p>':(listings.data.length?listings.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>অবস্থা: '+esc(x.status)+' · '+money(x.price_minor)+'</p>'+(x.rejection_note?'<p>'+esc(x.rejection_note)+'</p>':'')+'</article>').join(''):'এখনো কোনো পণ্য জমা হয়নি।');
}
async function loadCatalog(){
 const host=$('catalog');const {data,error}=await db.from('products').select('id,title,summary,category,price_minor,currency,delivery_type').eq('status','published').order('published_at',{ascending:false}).limit(60);
 if(error){host.innerHTML='<div class="tile">ক্যাটালগ লোড হয়নি। ডেটাবেস migration ও RLS যাচাই করুন।</div>';say('catalogMsg',error.message);return;}
 if(!data?.length){host.innerHTML='<div class="tile muted">এখনো কোনো অনুমোদিত পণ্য প্রকাশিত হয়নি।</div>';return;}
 host.innerHTML=data.map(p=>'<article class="tile product"><span class="small">'+esc(p.category)+'</span><h3>'+esc(p.title)+'</h3><p class="muted">'+esc(p.summary)+'</p><div class="price">'+money(p.price_minor)+'</div><span class="small">'+(p.delivery_type==='service'?'সেবা':'ডিজিটাল পণ্য')+'</span></article>').join('');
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
 const args={p_legal_name:$('legalName').value,p_shop_name:$('shopName').value,p_description:$('sellerDesc').value,p_contact_phone:$('sellerPhone').value};
 const {data,error}=await db.rpc('apply_as_seller',args);say('sellerMsg',error?'আবেদন ব্যর্থ: '+error.message:'আবেদন জমা হয়েছে। আবেদন আইডি: '+data);
}
async function submitProduct(){
 if(!user||profile?.role!=='seller'||!profile.is_active){say('productMsg','অনুমোদিত সক্রিয় বিক্রেতা অ্যাকাউন্ট প্রয়োজন।');return;}
 const title=$('productTitle').value.trim(),summary=$('productSummary').value.trim(),price=Number($('productPrice').value);
 if(title.length<3||summary.length<10||!Number.isFinite(price)||price<0){say('productMsg','নাম, ১০ অক্ষরের বিবরণ এবং সঠিক মূল্য দিন।');return;}
 const payload={seller_id:user.id,title,slug:slug(title),summary,description:$('productDescription').value,category:$('productCategory').value.trim(),price_minor:Math.round(price*100),delivery_type:$('deliveryType').value,status:'pending_review'};
 const {error}=await db.from('products').insert(payload);say('productMsg',error?'পণ্য জমা হয়নি: '+error.message:'পণ্য পর্যালোচনার জন্য জমা হয়েছে। অনুমোদনের আগে প্রকাশ হবে না।');
}
async function loadQueues(){
 const a=await db.from('seller_applications').select('id,legal_name,shop_name,description,contact_phone,created_at').eq('status','pending').order('created_at');
 $('sellerQueue').innerHTML=a.error?'<p>'+esc(a.error.message)+'</p>':(a.data.length?a.data.map(x=>'<article class="tile"><b>'+esc(x.shop_name)+'</b><p>'+esc(x.legal_name)+' · '+esc(x.contact_phone)+'</p><p>'+esc(x.description)+'</p><div class="row"><button class="btn primary" data-seller="'+x.id+'" data-approve="true">অনুমোদন</button><button class="btn" data-seller="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ আবেদন নেই।');
 const p=await db.from('products').select('id,title,summary,category,price_minor').eq('status','pending_review').order('created_at');
 $('productQueue').innerHTML=p.error?'<p>'+esc(p.error.message)+'</p>':(p.data.length?p.data.map(x=>'<article class="tile"><b>'+esc(x.title)+'</b><p>'+esc(x.category)+' · '+money(x.price_minor)+'</p><p>'+esc(x.summary)+'</p><div class="row"><button class="btn primary" data-product="'+x.id+'" data-approve="true">প্রকাশ অনুমোদন</button><button class="btn" data-product="'+x.id+'" data-approve="false">প্রত্যাখ্যান</button></div></article>').join(''):'কোনো অপেক্ষমাণ পণ্য নেই।');
}
document.addEventListener('click',async e=>{
 const b=e.target.closest('button');if(!b)return;
 if(b.id==='signupBtn')return auth('signup');if(b.id==='loginBtn')return auth('login');if(b.id==='resetBtn')return auth('reset');
 if(b.id==='logoutBtn'){await db.auth.signOut();return refresh();}
 if(b.id==='applySellerBtn')return applySeller();if(b.id==='submitProductBtn')return submitProduct();
 if(b.dataset.seller){const {error}=await db.rpc('review_seller_application',{p_application_id:b.dataset.seller,p_approve:b.dataset.approve==='true',p_note:b.dataset.approve==='true'?null:'অ্যাডমিন পর্যালোচনায় প্রত্যাখ্যাত'});say('adminMsg',error?.message||'বিক্রেতা আবেদনের সিদ্ধান্ত সংরক্ষিত।');return loadQueues();}
 if(b.dataset.product){const {error}=await db.rpc('review_product_listing',{p_product_id:b.dataset.product,p_approve:b.dataset.approve==='true',p_note:b.dataset.approve==='true'?null:'অ্যাডমিন পর্যালোচনায় প্রত্যাখ্যাত'});say('adminMsg',error?.message||'পণ্যের সিদ্ধান্ত সংরক্ষিত।');await loadQueues();return loadCatalog();}
});
async function start(){
 if(!cfg.supabaseUrl||!cfg.supabaseAnonKey){$('configNotice').classList.remove('hidden');$('configNotice').textContent='সংযোগ সেটআপ বাকি: config.js-এ সঠিক Supabase Project URL ও public anon/publishable key দিতে হবে। Service-role key কখনো এখানে দেবেন না।';$('catalog').innerHTML='<div class="tile">Supabase সংযোগ কনফিগার না হওয়া পর্যন্ত বাস্তব ক্যাটালগ বন্ধ।</div>';return;}
 if(!window.supabase?.createClient){$('configNotice').classList.remove('hidden');$('configNotice').textContent='Supabase client library লোড হয়নি। ইন্টারনেট সংযোগ পরীক্ষা করুন।';return;}
 db=window.supabase.createClient(cfg.supabaseUrl,cfg.supabaseAnonKey);
 db.auth.onAuthStateChange(()=>setTimeout(refresh,0));await refresh();
}
start().catch(e=>{say('authMsg','অ্যাপ চালু হয়নি: '+e.message);});
})();