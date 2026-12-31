const $ = selector => document.querySelector(selector);
const $$ = selector => [...document.querySelectorAll(selector)];
const gallery = $('#gallery');
const texts = $$('[data-en]').map(el => [el, el.textContent, el.dataset.en]);
let english = new URLSearchParams(location.search).get('lang') === 'en';
let tab = 'addon', slide = 0;
const t = (es,en) => english ? en : es;
const resources = [
 ['Addon.zip','Addon completo','Full addon','ZIP · 1.41 MiB'],
 ['Addon-Update.zip','Actualizar addon','Update addon','ZIP · 1.41 MiB'],
 ['Win64-Setup.exe','Instalar Companion','Install Companion','EXE · Windows x64'],
 ['Win64-Portable.zip','Companion portátil','Portable Companion','ZIP · Windows x64'],
 ['Companion-Sync.zip','Buzón opcional','Optional inbox','ZIP · Sync']
];
const images = [
 ['01-route.jpg','Ruta de misiones','Quest route'],
 ['02-arrow.jpg','Flecha de navegación','Navigation arrow'],
 ['03-flight.jpg','Progreso del vuelo','Flight progress'],
 ['now','Resumen','Overview'],
 ['upgrades','Mejoras de equipo','Gear upgrades'],
 ['strategy','Estrategia','Strategy']
];
function renderGallery(){
 const [asset,es,en] = images[slide];
 const isAddon = slide<3;
 $('#shot').src = 'assets/'+(isAddon ? asset : 'data-'+asset+'-'+t('es','en')+'-1280.png');
 $('#shot').alt = t(es,en);
 $('#caption').textContent = (isAddon ? 'Addon' : 'Companion')+' · '+t(es,en);
 $('#count').textContent = (slide+1)+' / 6 · '+(isAddon ? t('Versión anterior','Early build') : t('Datos de ejemplo','Sample data'));
}
function move(delta){slide=(slide+delta+images.length)%images.length;renderGallery()}
$$('[data-gallery]').forEach(button=>button.onclick=()=>{
 slide=Number(button.dataset.gallery); renderGallery(); gallery.showModal();
});
$('#exit').onclick=()=>gallery.close();
$('#prev').onclick=()=>move(-1);
$('#forward').onclick=()=>move(1);
gallery.onkeydown=event=>{
 if(event.key==='ArrowRight')move(1);
 if(event.key==='ArrowLeft')move(-1);
};
gallery.onclick=event=>{
 const rect=gallery.getBoundingClientRect();
 if(event.clientX<rect.left||event.clientX>rect.right||event.clientY<rect.top||event.clientY>rect.bottom)gallery.close();
};
function instructions(){
 const steps=tab==='addon'?[
  t('Cierra WoW y descarga el addon completo. Si ya tienes la instalación manual completa, usa «Actualizar addon».','Close WoW and download the full addon. For an existing full manual install, use “Update addon”.'),
  t('Extrae el ZIP dentro de <code>_forever_/Interface/AddOns</code>. Conserva las carpetas <code>ForeverLevelAI</code> y combina los archivos al actualizar.','Extract into <code>_forever_/Interface/AddOns</code>. Keep the <code>ForeverLevelAI</code> folder names and merge files when updating.'),
  t('Activa Forgeward en la selección de personajes. Entra y escribe <code>/fw</code> para abrir la guía.','Enable Forgeward on the character screen. Log in and type <code>/fw</code> to open the guide.')
 ]:[
  t('Instala el addon. El ZIP completo ya trae el buzón. Descarga el buzón opcional solo si falta <code>ForeverLevelAI_Sync</code> en AddOns.','Install the addon. The full ZIP includes the inbox. Download the optional inbox only if <code>ForeverLevelAI_Sync</code> is missing from AddOns.'),
  t('En Windows x64, ejecuta el instalador o extrae el ZIP portátil completo y abre <code>Forgeward.exe</code>. Necesitas WebView2.','On Windows x64, run the installer or extract the entire portable ZIP and open <code>Forgeward.exe</code>. WebView2 is required.'),
  t('Elige la carpeta <code>_forever_</code> y tu cuenta. Escribe <code>/reload</code> en WoW para guardar los datos de tu personaje.','Choose the <code>_forever_</code> folder and your account. Type <code>/reload</code> in WoW to save your character data.')
 ];
 $('#instructions').innerHTML=steps.map(s=>'<li>'+s+'</li>').join('');
 $$('[data-tab]').forEach(el=>{
  const selected=tab===el.dataset.tab;
  el.classList.toggle('chosen',selected);el.setAttribute('aria-pressed',String(selected));
 });
}
$$('[data-tab]').forEach(el=>el.onclick=()=>{tab=el.dataset.tab;instructions()});
function render(){
 document.documentElement.lang=t('es','en');
 document.title='Forgeward · '+t('Addon y Companion para','Addon and Companion for')+' WoW Forever';
 texts.forEach(([el,es,en])=>el.textContent=t(es,en));
 $('#lang span').textContent=t('ES','EN');$('.switch').textContent=t('EN','ES');
 for(const [id,es,en] of [['lang','Switch to English','Cambiar a español'],['menu','Menú','Menu'],['exit','Cerrar','Close'],['prev','Anterior','Previous'],['forward','Siguiente','Next']]){
  $('#'+id).setAttribute('aria-label',t(es,en));
 }
 $('#files').replaceChildren();
 for(const [file,es,en,info] of resources){
  const a=document.createElement('a');
  a.href='downloads/Forgeward-0.1.0-'+file;a.download='';
  a.innerHTML='<svg><use href="#down"/></svg>'+t(es,en)+'<small>'+info+'</small>';
  a.onclick=()=>{tab=file.startsWith('Addon')?'addon':'companion';instructions()};
  $('#files').append(a);
 }
 instructions();if(gallery.open)renderGallery();
}
$('#lang').onclick=()=>{english=!english;render()};
function menu(open){
 $('#nav').classList.toggle('open',open);$('#menu').setAttribute('aria-expanded',String(open));
}
$('#menu').onclick=()=>menu(!$('#nav').classList.contains('open'));
$('#nav').onclick=()=>menu(false);
document.addEventListener('keydown',e=>{if(e.key==='Escape')menu(false)});
const links=$$('#nav a');
function mark(){
 let hash='#top';
 if($('#faq').getBoundingClientRect().top<=150 || window.innerHeight+scrollY>=document.body.scrollHeight-4)hash='#faq';
 else if($('#downloads').getBoundingClientRect().top<=155)hash='#install';
 else if($('#products').getBoundingClientRect().top<=170){
  hash=(location.hash==='#companion'||$('#companion').getBoundingClientRect().top<155 && $('#addon').getBoundingClientRect().bottom<140)?'#companion':'#addon';
 }
 links.forEach(a=>a.classList.toggle('current',a.hash===hash));
}
addEventListener('scroll',mark,{passive:true});addEventListener('hashchange',route);
function route(){
 if(['#companion','#addon'].includes(location.hash)){
  tab=location.hash.slice(1);instructions();
 }
 mark();
}
render();route();

