#!/usr/bin/env python3
"""正文里的经文出处：点一下就地看和合本原文，再点进整章。文档版与现场版共用。"""

TPL = """
a.rf{color:{acc_d};text-decoration:none;border-bottom:1.5px dotted {acc};
  cursor:pointer;-webkit-tap-highlight-color:transparent;font-weight:600;white-space:nowrap}
a.rf:active{background:{acc_bg}}
#rfbd{position:fixed;inset:0;background:rgba(20,17,12,.42);z-index:900;
  opacity:0;transition:opacity .16s}
#rfbd.on{opacity:1}
#rfsh{position:fixed;left:0;right:0;bottom:0;z-index:901;background:{card};
  border-top:1.5px solid {edge};border-radius:20px 20px 0 0;
  box-shadow:0 -12px 40px rgba(0,0,0,.22);transform:translateY(102%);
  transition:transform .2s cubic-bezier(.2,.8,.3,1);
  padding:8px 18px calc(18px + env(safe-area-inset-bottom));
  max-height:72vh;display:flex;flex-direction:column}
#rfsh.on{transform:translateY(0)}
@media(min-width:760px){.app #rfbd,.app #rfsh{position:absolute}
  .app #rfsh{border-radius:20px 20px 34px 34px}}
#rfbd[hidden],#rfsh[hidden]{display:none}
#rfsh .hd{flex:none;display:flex;align-items:center;gap:10px;padding:6px 0 8px}
#rfsh .gb{position:absolute;top:7px;left:50%;transform:translateX(-50%);
  width:38px;height:4px;border-radius:99px;background:{edge}}
#rfsh .rt{flex:1;min-width:0;font-weight:800;font-size:.94rem;margin:0;
  overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#rfsh .op{flex:none;text-decoration:none;font-size:.76rem;font-weight:800;color:{on_acc};
  background:{acc};border-radius:99px;padding:7px 12px;white-space:nowrap}
#rfsh .bd{overflow-y:auto;scrollbar-width:none;font-family:var(--serif);
  font-size:1.02rem;line-height:1.86;padding-bottom:4px;text-wrap:pretty}
#rfsh .bd::-webkit-scrollbar{display:none}
#rfsh .bd i{display:block;padding:2px 0}
#rfsh .bd sup{font-family:var(--sans);font-size:.64rem;font-weight:800;
  color:{acc_d};margin-right:4px;vertical-align:.34em;
  font-variant-numeric:oldstyle-nums tabular-nums}
#rfsh .mo{font-family:var(--sans);font-size:.74rem;color:{muted};padding-top:6px}
#rfsh .cv{font-family:var(--sans);font-size:.72rem;color:{muted};padding:6px 0 0}
"""

JS = r"""
(function(){
  var V=window.__V||{}, BIB=window.__BIB||"";
  var bd=document.createElement('div'); bd.id='rfbd'; bd.hidden=true;
  var sh=document.createElement('div'); sh.id='rfsh'; sh.hidden=true;
  sh.innerHTML='<div class="gb"></div><div class="hd"><p class="rt"></p>'+
    '<a class="op" target="_blank" rel="noopener">在圣经里打开 ›</a></div>'+
    '<div class="bd"></div><p class="cv">和合本（简体）</p>';
  var host=document.querySelector('.app')||document.body;
  host.appendChild(bd); host.appendChild(sh);
  function esc(s){return s.replace(/[&<>]/g,function(c){
    return {'&':'&amp;','<':'&lt;','>':'&gt;'}[c]})}
  function close(){bd.classList.remove('on');sh.classList.remove('on');
    setTimeout(function(){bd.hidden=true;sh.hidden=true},200)}
  function open(k){
    var d=V[k]; if(!d)return;
    sh.querySelector('.rt').textContent=d.t;
    var a=sh.querySelector('.op');
    if(BIB){a.href=BIB+'#'+k;a.hidden=false}else{a.hidden=true}
    sh.querySelector('.bd').innerHTML=d.v.map(function(x){
      return '<i><sup>'+x[1]+'</sup>'+esc(x[2])+'</i>'}).join('')+
      (d.m?'<p class="mo">还有下文，点右上角看整章。</p>':'');
    bd.hidden=false;sh.hidden=false;
    void sh.offsetHeight;   /* 强制回流，过渡才有起点；不靠 rAF，页面被挂起也能开 */
    bd.classList.add('on');sh.classList.add('on');
  }
  var split=false;
  if(window.parent!==window){
    window.addEventListener('message',function(e){if(e.data&&e.data.splitMode)split=true});
    try{window.parent.postMessage({studyReady:1},'*')}catch(_){}
  }
  bd.onclick=close;
  document.addEventListener('keydown',function(e){if(e.key==='Escape')close()});
  document.addEventListener('click',function(e){
    var a=e.target.closest&&e.target.closest('a.rf'); if(!a)return;
    e.preventDefault(); e.stopPropagation();
    /* 并排模式下不弹卡片，直接让左边的圣经栏翻过去 */
    if(split){try{window.parent.postMessage({studyRef:a.dataset.r},'*');return}catch(_){}}
    open(a.dataset.r);
  },true);
})();
"""


APP = dict(card="var(--card)", edge="var(--edge)", acc="var(--amber)", acc_d="var(--amber-d)",
           acc_bg="var(--amber-bg)", muted="var(--ink3)", on_acc="#2C2A24")
DOC = dict(card="var(--paper)", edge="var(--rule)", acc="var(--rubric)", acc_d="var(--rubric)",
           acc_bg="var(--rubric-soft)", muted="var(--ink-3)", on_acc="#FCFBF9")

def css(t=APP):
    out = TPL
    for k, v in t.items():
        out = out.replace("{" + k + "}", v)
    return out
