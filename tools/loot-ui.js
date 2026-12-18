'use strict';
const $=id=>document.getElementById(id)
const shapes={
 chest:'M3 10V7q0-3 3-3h12q3 0 3 3v12H3Z M3 10h7v4h4v-4h7 M7 4v6 M17 4v6',
 left:'M15 5l-7 7 7 7',right:'M9 5l7 7-7 7',search:'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0M15 15l6 6',
 star:'M12 2l3 6 7 1-5 5 1 7-6-3-6 3 1-7-5-5 7-1Z',
 gate:'M3 21V10a9 9 0 0 1 18 0v11h-5V10a4 4 0 0 0-8 0v11ZM3 12h5m8 0h5M12 1v5',
 skull:'M8 21v-4a8 8 0 1 1 8 0v4ZM8 10a1 1 0 1 1 0 2 1 1 0 1 1 0-2m8 0a1 1 0 1 1 0 2 1 1 0 1 1 0-2M12 18v3',
 sword:'M7 14L17 4l4-1-1 5-10 9M4 12l8 8M3 21l5-5',
 armor:'M8 3l-6 4 3 5 2-1v10h10V11l2 1 3-5-6-4q-4 7-8 0Z M7 16h10',
 scroll:'M6 3h13a2 2 0 0 1 2 2v3h-4M7 16V5a2 2 0 0 0-4 0v1h4m10 13V5a2 2 0 0 1 2-2M3 16h10v3a2 2 0 0 0 4 0M3 16v3a2 2 0 0 0 2 2h10M10 8h4m-4 4h3',
 gem:'M3 9l5-6h8l5 6-9 12ZM3 9h18M8 3l-1 6 5 12 5-12-1-6',
 vial:'M9 3h6m-5 0v7l-6 9q0 2 2 2h12q2 0 2-2l-6-9V3M8 14h8',
 ring:'M12 7a7 7 0 1 1-.1 0M8 4l4-2 4 2-4 4Z',
 close:'M6 6l12 12M6 18L18 6'
}
const icon=k=>'<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+shapes[k]+'"/></svg>'
const esc=v=>String(v).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const norm=v=>String(v).toLowerCase().replaceAll('ё','е').replace(/[^a-zа-я0-9]/g,'')
const colors=['#a3abb4','#dee6ed','#82d78e','#77baff','#c39afa','#ffaf64']
const qualities=['Низкое','Обычное','Необычное','Редкое','Эпическое','Легендарное']
const slots=['','Голова','Шея','Плечи','Рубашка','Грудь','Пояс','Ноги','Ступни','Запястья','Кисти рук','Палец','Аксессуар','Одноручное','Щит','Дальний бой','Спина','Двуручное','Сумка','Гербовая накидка','Грудь','Правая рука','Левая рука','Левая рука','Боеприпасы','Метательное','Дальний бой','Колчан','Реликвия']
const categories=['Все типы','Оружие','Броня','Аксессуары','Рецепты','Задания','Прочее']
function info(id){
 const [name,q,l,c,sub,slot]=items[id]
 const type=c===2?1:c===4?([2,11,12].includes(slot)?3:2):c===9?4:c===12?5:6
 const kind=c===2?['Топор','Двуручный топор','Лук','Ружьё','Дробящее','Двуручное дробящее','Древковое','Меч','Двуручный меч','','Посох','','','Кистевое','','Кинжал','Метательное','','Арбалет','Жезл'][sub]:c===4?['','Ткань','Кожа','Кольчуга','Латы'][sub]:c===0?'Расходуемое':c===7?'Материал':''
 return {name,q,l,type,symbol:c===0?'vial':['gem','sword','armor','ring','scroll','scroll','gem'][type],desc:[kind,slots[slot]].filter(Boolean).join(' · ')||categories[type]}
}
const sources=new Map(),rows=[]
zones.forEach((zone,z)=>zone.b.forEach((boss,b)=>boss.loot.forEach(([id,chance])=>{
 const row={...info(id),id,z,b,chance}
 rows.push(row)
 if(!sources.has(id))sources.set(id,[])
 sources.get(id).push(row)
})))
let marks=new Set()
try{marks=new Set(JSON.parse(localStorage.getItem('dlt-preview-favorites')||'[]'))}catch{}
const state={z:4,b:7,q:0,type:0,sort:'chance',dir:-1,fav:false,search:''}
const past=[],future=[],lastBoss={},lastZone=[4,zones.findIndex(z=>z.raid)]
const zone=()=>zones[state.z],boss=()=>zone().b[state.b]
const chance=v=>v?v.toLocaleString('ru-RU')+' %':'—'
const levels=z=>z.lo+(z.hi&&z.hi!==z.lo?'–'+z.hi:'')
const path=r=>zones[r.z].title+' › '+zones[r.z].b[r.b].title
const star=id=>'<button class="star '+(marks.has(id)?'mark':'')+'" aria-pressed="'+marks.has(id)+'" data-star="'+id+'" title="'+(marks.has(id)?'Убрать из избранного':'В избранное')+'">'+icon('star')+'</button>'
const picture=r=>'<i class="pic" style="color:'+colors[r.q]+'">'+icon(r.symbol)+'</i>'
const empty=(msg,action='Сбросить фильтры')=>'<div class="empty">'+msg+'<button data-reset>'+action+'</button></div>'
function go(next,save=true){
 if(save) {past.push({...state,search:''});future.length=0}
 Object.assign(state,{search:'',fav:false},next)
 lastBoss[state.z]=state.b
 lastZone[+!!zone().raid]=state.z
 $('query').value=state.search
 if($('detail').open)$('detail').close()
 render()
}
function visit(z,b=lastBoss[z]??-1){go({z,b})}
function historyMove(from,to){
 if(!from.length)return
 to.push({...state,search:''})
 go(from.pop(),false)
}
function step(n){
 const b=state.b+n
 if(!state.search&&!state.fav&&b>=-1&&b<zone().b.length)visit(state.z,b)
}
function nav(){
 const raid=!!zone().raid
 $('back').disabled=!past.length
 $('forward').disabled=!future.length
 $('raids').classList.toggle('active',raid)
 $('dungeons').classList.toggle('active',!raid)
 $('fav').classList.toggle('active',state.fav&&!state.search)
 $('fav').innerHTML=icon('star')+'Избранное · '+marks.size
 $('size').textContent=zone().size?zone().size+' игр.':''
 const oldZ=$('zones').scrollTop,oldB=$('bosses').scrollTop
 $('zones').innerHTML=zones.map((z,i)=>!!z.raid===raid?'<button data-zone="'+i+'" class="'+(i===state.z?'active':'')+'">'+icon('gate')+'<span>'+esc(z.title)+'</span><small>'+levels(z)+'</small></button>':'').join('')
 const all=zone().b.reduce((sum,b)=>sum+b.loot.length,0)
 $('bosses').innerHTML=[{title:'Вся добыча'},...zone().b].map((b,i)=>'<button data-boss="'+(i-1)+'" class="'+(state.b===i-1&&!state.fav?'active':'')+'">'+icon(!i||['Trash','Shared'].includes(b.en)?'chest':'skull')+'<span>'+esc(b.title)+'</span><small>'+(i?b.loot.length:all)+'</small></button>').join('')
 for(const [id,y] of [['zones',oldZ],['bosses',oldB]]){
  const list=$(id),a=list.querySelector('.active')
  list.scrollTop=y
  if(a){const box=a.getBoundingClientRect(),view=list.getBoundingClientRect()
   if(box.top<view.top)list.scrollTop+=box.top-view.top
   if(box.bottom>view.bottom)list.scrollTop+=box.bottom-view.bottom}
 }
}
function search(){
 const term=norm(state.search)||state.search,hits=[]
 function hit(z,b,id,title,desc,sym){
  hits.push('<button class="hit" data-target="'+[z,b,id].join(',')+'">'+sym+'<span>'+esc(title)+'<small>'+esc(desc)+'</small></span></button>')
 }
 zones.forEach((z,i)=>{
  if(norm(z.title+z.en).includes(term))hit(i,-1,0,z.title,(z.raid?'Рейд':'Подземелье')+' · '+levels(z),icon('gate'))
  z.b.forEach((b,j)=>{if(norm(b.title+b.en).includes(term))hit(i,j,0,b.title,z.title,icon('skull'))})
 })
 for(const r of rows)if(String(r.id)===term||norm(r.name).includes(term))hit(r.z,r.b,r.id,r.name,path(r),picture(r))
 $('content').innerHTML='<div class="bar"><h2>Поиск по всем источникам · '+hits.length+'</h2><button data-reset>Закрыть</button></div><div class="table">'+(hits.join('')||empty('Совпадений нет','Очистить поиск'))+'</div>'
 $('status').textContent='Enter — первый результат · Названия предметов на английском'
}
const options=(a,value)=>a.map((s,i)=>'<option value="'+i+'" '+(i===value?'selected':'')+'>'+s+'</option>').join('')
function render(){
 nav()
 if(state.search)return search()
 const {fav,z,b,q,type,dir,sort}=state
 const base=rows.filter(r=>fav?marks.has(r.id):r.z===z&&(b<0||r.b===b))
 const data=base.filter(r=>r.q>=q&&(!type||r.type===type))
 data.sort((a,b)=>((sort==='chance'||sort==='l')&&(!a[sort]-!b[sort]))||dir*(sort==='name'?a.name.localeCompare(b.name):a[sort]-b[sort])||b.q-a.q||a.name.localeCompare(b.name))
 const head=(key,label)=>'<button data-sort="'+key+'" class="'+(sort===key?'sorted':'')+'">'+label+(sort===key?(dir>0?' ↑':' ↓'):'')+'</button>'
 const heading=fav?'Избранное':boss()?.title||'Вся добыча'
 const context=fav?'Все источники':zone().title+' · '+levels(zone())+' ур.'
 const title='<div class="title"><div><small>'+esc(context)+'</small><h1>'+esc(heading)+'</h1></div>'+(fav?'<button data-return>Вернуться</button>':'<div class="flex"><button data-step="-1" class="arrow" title="Предыдущий источник" '+(b<0?'disabled':'')+'>'+icon('left')+'</button><button data-step="1" class="arrow" title="Следующий источник" '+(b===zone().b.length-1?'disabled':'')+'>'+icon('right')+'</button></div>')+'</div>'
 const tools='<div class="tools"><select id="type" aria-label="Тип предмета">'+options(categories,type)+'</select><select id="quality" aria-label="Минимальное качество">'+options(['Любое качество','Обычное+','Необычное+','Редкое+','Эпическое+','Легендарное'],q)+'</select>'+(q||type?'<button data-reset>Сбросить</button>':'')+'<small class="right">'+data.length+' из '+base.length+'</small></div>'
 const table='<div class="row head">'+head('name','Предмет')+head('l','Ур.')+head('chance','Шанс')+'</div>'+data.map(r=>'<div class="row"><button class="cell" data-item="'+r.id+'" style="color:'+colors[r.q]+'">'+picture(r)+'<span>'+esc(r.name)+'<small>'+esc(fav?path(r):b<0?zone().b[r.b].title:r.desc)+'</small></span></button><span class="muted">'+(r.l||'—')+'</span><span title="'+(r.chance?'Наблюдаемый шанс':'Нет данных о шансе')+'">'+chance(r.chance)+'</span>'+star(r.id)+'</div>').join('')
 $('content').innerHTML=title+tools+'<div class="table">'+(data.length?table:base.length?empty('Под эти фильтры ничего не подходит'):fav?empty('Нажмите звезду рядом с предметом','К добыче'):empty('Отдельной таблицы нет. Проверьте общую добычу.','Вся добыча'))+'</div>'
 $('status').textContent='Шанс по наблюдениям EG Link'+(!fav&&boss()?.seen?' · Окон добычи: '+boss().seen:'')+' · «—» нет данных'
}
function detail(id){
 const r=info(id),d=$('detail')
 d.innerHTML='<div class="split"><div class="flex" style="color:'+colors[r.q]+'">'+picture(r)+'<b>'+esc(r.name)+'</b></div>'+star(id)+'<button title="Закрыть" data-close>'+icon('close')+'</button></div><p>'+[qualities[r.q],r.desc,r.l?'Уровень '+r.l:'','ID '+id].filter(Boolean).join(' · ')+'</p><h2>Где добыть</h2>'+sources.get(id).map(s=>'<button class="hit split" data-target="'+[s.z,s.b,-id].join(',')+'"><span>'+esc(zones[s.z].b[s.b].title)+'<small>'+esc(zones[s.z].title)+'</small></span>'+chance(s.chance)+'</button>').join('')
 if(!d.open)d.showModal()
}
$('back').onclick=()=>historyMove(past,future)
$('forward').onclick=()=>historyMove(future,past)
$('fav').onclick=()=>go({fav:!state.fav,q:0,type:0})
$('raids').onclick=()=>visit(lastZone[1])
$('dungeons').onclick=()=>visit(lastZone[0])
$('query').oninput=e=>{state.search=e.target.value.trim();render()}
$('content').onchange=e=>{state[e.target.id==='type'?'type':'q']=+e.target.value;render();$(e.target.id).focus()}
document.addEventListener('click',e=>{
 const button=e.target.closest('button')
 if(!button)return
 const d=button.dataset
 if('zone'in d)visit(+d.zone)
 if('boss'in d)visit(state.z,+d.boss)
 if('step'in d)step(+d.step)
 if('return'in d)go({fav:false})
 if('reset'in d){
  if(state.search){$('query').value=state.search='';render()}
  else if(state.fav&&!marks.size)go({fav:false})
  else if(!state.fav&&boss()&&!boss().loot.length)visit(state.z,-1)
  else {state.q=state.type=0;render()}
 }
 if('sort'in d){state.dir=state.sort===d.sort?-state.dir:d.sort==='name'?1:-1;state.sort=d.sort;render()}
 if('item'in d)detail(+d.item)
 if('close'in d)$('detail').close()
 if('target'in d){
  const [z,b,id]=d.target.split(',').map(Number)
  go({z,b,q:0,type:0})
  if(id){
   const cell=document.querySelector('[data-item="'+Math.abs(id)+'"]')
   if(cell){
    cell.closest('.row').classList.add('found')
    cell.scrollIntoView?.({block:'nearest'})
   }
   if(id>0)detail(id)
  }
 }
 if('star'in d){
  const id=+d.star,top=document.querySelector('.table').scrollTop
  if(marks.has(id))marks.delete(id);else marks.add(id)
  try{localStorage.setItem('dlt-preview-favorites',JSON.stringify([...marks]))}catch{}
  render();document.querySelector('.table').scrollTop=top
  if($('detail').open)detail(id)
 }
})
document.addEventListener('keydown',e=>{
 if($('detail').open||e.ctrlKey||e.metaKey||e.altKey)return
 if(e.key==='Escape'){
  if(state.search){$('query').value=state.search='';render()}
  else if(document.activeElement!==$('query'))historyMove(past,future)
  $('query').blur();e.preventDefault();return
 }
 if(e.target===$('query')){
  if(e.key==='Enter'){const t=document.querySelector('.hit');if(t){e.target.blur();t.click()}}
  return
 }
 if(e.target.tagName==='SELECT')return
 if(e.key==='/'){e.preventDefault();$('query').focus();$('query').select()}
 if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();step(e.key==='ArrowRight'?1:-1)}
})
$('logo').innerHTML=icon('chest');$('glass').innerHTML=icon('search')
$('back').innerHTML=icon('left');$('forward').innerHTML=icon('right')
render()
