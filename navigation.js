(()=> {
'use strict';
const pages=['home','market','cart','orders','seller','seller-earnings','account','profile','refunds','help','admin'];
const titles={home:'ড্যাশবোর্ড',market:'মার্কেটপ্লেস',cart:'কার্ট',orders:'আমার অর্ডার',seller:'বিক্রেতা কেন্দ্র','seller-earnings':'বিক্রেতার আয়',account:'অ্যাকাউন্ট সেটিংস',profile:'আমার প্রোফাইল',refunds:'রিফান্ড',help:'সহায়তা',admin:'অ্যাডমিন'};
const nav=document.getElementById('primaryNav');
const toggle=document.getElementById('mobileNavToggle');
const adminLink=document.getElementById('adminNavLink');
const adminPanel=document.getElementById('adminPanel');
const loginCta=document.getElementById('loginCta');
const accountPageTitle=document.getElementById('accountPageTitle');
let current='';
let authenticated=false;
const initialRequestedRoute=location.hash.replace(/^#/,'').trim();
let initialAuthResolution=true;
function adminAllowed(){return !!adminPanel&&!adminPanel.classList.contains('hidden');}
function syncAdminLink(){
 if(!adminLink)return;
 const allowed=authenticated&&adminAllowed();
 adminLink.classList.toggle('hidden',!allowed);
 if(!allowed&&location.hash==='#admin')navigate('account',true);
}
function setAuthenticated(value){
 authenticated=!!value;
 document.body.classList.toggle('is-authenticated',authenticated);
 if(nav)nav.classList.toggle('hidden',!authenticated);
 if(toggle)toggle.classList.toggle('hidden',!authenticated);
 if(loginCta)loginCta.classList.toggle('hidden',authenticated);
 if(accountPageTitle)accountPageTitle.textContent=authenticated?'অ্যাকাউন্ট সেটিংস':'লগইন';
 if(!authenticated)navigate('account',true);
 else if(initialAuthResolution){
  initialAuthResolution=false;
  const requested=pages.includes(initialRequestedRoute)&&initialRequestedRoute!=='account'?initialRequestedRoute:'home';
  navigate(requested,true);
 }
 else if(!current||current==='account')navigate('home',true);
 syncAdminLink();
}
function navigate(route,replace){
 if(!authenticated)route='account';
 else if(!pages.includes(route))route='home';
 if(route==='admin'&&!adminAllowed())route='account';
 const page=document.querySelector('[data-route-page="'+route+'"]');
 if(!page)route=authenticated?'home':'account';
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
 if(toggle)toggle.setAttribute('aria-expanded','false');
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
window.addEventListener('takiyahub:auth-state',event=>setAuthenticated(event.detail?.authenticated===true));
window.addEventListener('hashchange',fromHash);
window.addEventListener('popstate',fromHash);
if(adminPanel&&window.MutationObserver)new MutationObserver(syncAdminLink).observe(adminPanel,{attributes:true,attributeFilter:['class']});
window.__takiyaHubAuthState=setAuthenticated;
setAuthenticated(window.__takiyaHubAuthenticated===true);
})();
