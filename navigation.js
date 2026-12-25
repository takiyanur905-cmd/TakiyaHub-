(()=> {
'use strict';
const pages=['home','market','services','classifieds','directory','jobs','leads','seller','account','help','guides','sponsored','admin'];
const titles={home:'হোম',market:'পণ্য',services:'সেবা',classifieds:'ক্লাসিফাইড',directory:'ব্যবসা ডিরেক্টরি',jobs:'চাকরি',leads:'Lead Generation',seller:'বিক্রেতা কেন্দ্র',account:'অ্যাকাউন্ট',help:'সহায়তা',guides:'গাইড',sponsored:'স্পনসরড',admin:'অ্যাডমিন'};
const nav=document.getElementById('primaryNav');
const toggle=document.getElementById('mobileNavToggle');
const adminLink=document.getElementById('adminNavLink');
const adminPanel=document.getElementById('adminPanel');
let current='';
function adminAllowed(){return !!adminPanel&&!adminPanel.classList.contains('hidden');}
function syncAdminLink(){
 if(!adminLink)return;
 const allowed=adminAllowed();
 adminLink.classList.toggle('hidden',!allowed);
 if(!allowed&&location.hash==='#admin')navigate('account',true);
}
function navigate(route,replace){
 if(!pages.includes(route))route='home';
 if(route==='admin'&&!adminAllowed())route='account';
 const page=document.querySelector('[data-route-page="'+route+'"]');
 if(!page)route='home';
 if(current!==route){
  document.querySelectorAll('[data-route-page]').forEach(el=>{
   const active=el.dataset.routePage===route;
   el.classList.toggle('is-active',active);
  });
  current=route;
 }
 document.querySelectorAll('#primaryNav a[href^="#"]').forEach(link=>{
  const active=link.getAttribute('href')==='#'+route;
  if(active)link.setAttribute('aria-current','page');
  else link.removeAttribute('aria-current');
 });
 if(toggle){toggle.setAttribute('aria-expanded','false');}
 if(nav)nav.classList.remove('is-open');
 document.title='TakiyaHub | '+(titles[route]||titles.home);
 if(replace&&location.hash!=='#'+route)history.replaceState(null,'','#'+route);
 if(!replace&&location.hash!=='#'+route)location.hash=route;
 window.scrollTo({top:0,behavior:window.matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth'});
}
function fromHash(){
 const raw=location.hash.replace(/^#/,'').trim();
 navigate(pages.includes(raw)?raw:'home',!raw||!pages.includes(raw));
}
if(toggle&&nav){
 toggle.addEventListener('click',()=>{
  const open=!nav.classList.contains('is-open');
  nav.classList.toggle('is-open',open);
  toggle.setAttribute('aria-expanded',String(open));
 });
 nav.addEventListener('click',event=>{
  if(event.target.closest('a')){nav.classList.remove('is-open');toggle.setAttribute('aria-expanded','false');}
 });
}
window.addEventListener('hashchange',fromHash);
window.addEventListener('popstate',fromHash);
if(adminPanel&&window.MutationObserver){
 new MutationObserver(syncAdminLink).observe(adminPanel,{attributes:true,attributeFilter:['class']});
}
syncAdminLink();
fromHash();
})();