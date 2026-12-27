#!/usr/bin/env python3
"""从 series/<系列>/json/ 的结构化数据生成查经网页。

单一数据源：JSON 是权威，网页是产物。加一课只要加一个 JSON 并登记进 series.json。

用法：
    python3 scripts/build-web.py series/约翰福音05 [输出.html]
"""
import html
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
import json as _j
sys.path.insert(0, str(Path(__file__).resolve().parent))
import refui, scripture as SC
_CAT = _j.loads((ROOT/"catalog.json").read_text(encoding="utf-8")) if (ROOT/"catalog.json").exists() else {}
HOME = _CAT.get("home", "")
BIBLE = _CAT.get("bible", "")
E = html.escape


_TAGS = {"&lt;b&gt;": "<b>", "&lt;/b&gt;": "</b>", "&lt;i&gt;": "<i>",
         "&lt;/i&gt;": "</i>", "&lt;br&gt;": "<br>"}


def esc(x):
    """正文用：转义之后放行 <b> <i> <br> 这几个我们自己写在 JSON 里的标记。"""
    out = E(str(x), quote=False)
    for a, b in _TAGS.items():
        out = out.replace(a, b)
    return out


def attr(x):
    return E(str(x), quote=True)


CSS = """
/* 字号可调：html 的 font-size 是总闸，所有正文用 rem */
html{font-size:16px;-webkit-text-size-adjust:100%}
html[data-fs="s"]{font-size:15px}
html[data-fs="l"]{font-size:17.5px}
html[data-fs="xl"]{font-size:19px}

:root{
  --paper:#FCFBF9; --surface:#F4F2ED; --sunk:#EDEAE3;
  --ink:#16171B; --ink-2:#565B66; --ink-3:#868C99;
  --rule:#DCD7CD; --rule-soft:#E9E5DD;
  --rubric:#A5322B; --rubric-soft:rgba(165,50,43,.075); --rubric-line:rgba(165,50,43,.3);
  /* 四层原来各有一个颜色，太花；统一成墨色，靠环节名区分 */
  --obs:#565B66; --exp:#565B66; --thg:#565B66; --app:#565B66;
  --care:#9A5A0E; --care-bg:rgba(154,90,14,.07);
  /* 全部系统字体，不依赖任何外部字体服务 */
  --serif:"Songti SC","STSong","Noto Serif CJK SC","Source Han Serif SC","SimSun",serif;
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei","Noto Sans CJK SC",system-ui,-apple-system,sans-serif;
  --mono:ui-monospace,"SF Mono",Menlo,Consolas,"Courier New",monospace;
  --pad:20px; --bar:52px;
}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){
  --paper:#141519; --surface:#1B1D23; --sunk:#22252C;
  --ink:#E9E7E2; --ink-2:#A0A6B1; --ink-3:#767C88;
  --rule:#2E323B; --rule-soft:#25282F;
  --rubric:#E2857A; --rubric-soft:rgba(226,133,122,.11); --rubric-line:rgba(226,133,122,.32);
  --obs:#868C99; --exp:#868C99; --thg:#868C99; --app:#868C99;
  --care:#DFA85C; --care-bg:rgba(223,168,92,.11);
}}
:root[data-theme="dark"]{
  --paper:#141519; --surface:#1B1D23; --sunk:#22252C;
  --ink:#E9E7E2; --ink-2:#A0A6B1; --ink-3:#767C88;
  --rule:#2E323B; --rule-soft:#25282F;
  --rubric:#E2857A; --rubric-soft:rgba(226,133,122,.11); --rubric-line:rgba(226,133,122,.32);
  --obs:#868C99; --exp:#868C99; --thg:#868C99; --app:#868C99;
  --care:#DFA85C; --care-bg:rgba(223,168,92,.11);
}
*{box-sizing:border-box}
body{background:var(--paper);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.85;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end;
  overscroll-behavior-y:none}
.wrap{max-width:44rem;margin:0 auto;
  padding-left:max(var(--pad),env(safe-area-inset-left));
  padding-right:max(var(--pad),env(safe-area-inset-right))}
h1,h2,h3,h4{font-family:var(--serif);text-wrap:balance;line-height:1.35;margin:0}
p{margin:0 0 1em}
p,li,.bigidea,.why,.a,.q-t,.ctxp,.pit .said,.pit .resp,.dq,.selfapp p,.tier .pos,.tier .script{text-wrap:pretty}
a{color:var(--rubric)}
:focus-visible{outline:2px solid var(--rubric);outline-offset:2px}

/* 页面自己管滚动：外层容器（比如 artifact 的框）滚不滚，都不影响这一页
   注意只能用 100dvh，不能用 height:100% —— 那会在 artifact 里塌成零高 */
.doc{height:100dvh;overflow-y:auto;overflow-x:hidden;
  scrollbar-gutter:stable both-edges}   /* 两侧等宽，滚动条不偏心 */

/* ── 顶栏 ── */
.top{position:sticky;top:0;z-index:30;padding-top:max(env(safe-area-inset-top,0px),var(--cd-safe-top,0px));background:color-mix(in srgb,var(--paper) 93%,transparent);
  backdrop-filter:blur(10px);border-bottom:1px solid var(--rule)}
.top .wrap{display:flex;align-items:center;gap:8px;min-height:var(--bar)}
.home{flex:none;text-decoration:none;font-size:.76rem;font-weight:500;color:var(--ink-2);
  background:var(--sunk);border-radius:3px;padding:7px 10px;white-space:nowrap}
.home:hover{color:var(--rubric)}
.mark{font-family:var(--serif);font-weight:700;font-size:.94rem;white-space:nowrap;
  overflow:hidden;text-overflow:ellipsis}
.mark span{color:var(--rubric)}
.seg-ctl{display:flex;gap:2px;background:var(--sunk);padding:3px;border-radius:3px;flex:none}
.seg-ctl button{font-size:.78rem;border:0;background:none;color:var(--ink-2);
  padding:0 11px;min-height:34px;cursor:pointer;border-radius:2px;white-space:nowrap;
  font-family:var(--sans);-webkit-tap-highlight-color:transparent}
.viewsw button[aria-pressed="true"]{background:var(--rubric);color:var(--paper)}
.fsw button{font-family:var(--mono);padding:0 9px;font-size:.8rem}
.tabs{margin-left:auto}
.tabs button{font-family:var(--mono);font-size:.75rem}
.tabs button[aria-selected="true"]{background:var(--paper);color:var(--rubric);font-weight:500;
  box-shadow:0 1px 2px rgba(0,0,0,.07)}

/* 手机：课次切到底部，拇指够得着；顶栏只留一行 */
@media(max-width:640px){
  :root{--pad:16px;--bar:48px}
  .mark{font-size:.86rem;max-width:8em}
  .tabs{position:fixed;left:0;right:0;bottom:0;margin:0;border-radius:0;z-index:40;
    background:color-mix(in srgb,var(--paper) 96%,transparent);backdrop-filter:blur(10px);
    border-top:1px solid var(--rule);box-shadow:0 -1px 10px rgba(0,0,0,.07);
    padding:6px max(12px,env(safe-area-inset-left))
            calc(6px + env(safe-area-inset-bottom)) max(12px,env(safe-area-inset-right))}
  .tabs button{flex:1;min-height:40px;font-size:.8rem}
  .doc{padding-bottom:74px}
}

/* 视图切换 */
body[data-view="member"] .leader-only{display:none}
body[data-view="leader"] .member-only{display:none}

/* ── 系列头 ── */
header.hero{padding:48px 0 36px;border-bottom:1px solid var(--rule)}
.eyebrow{font-family:var(--mono);font-size:.72rem;letter-spacing:.2em;color:var(--rubric);
  text-transform:uppercase;margin:0 0 14px}
h1{font-size:clamp(1.75rem,7vw,2.35rem);letter-spacing:-.01em;margin-bottom:6px}
.sub{color:var(--ink-3);font-size:.94rem;margin:0 0 20px;font-family:var(--serif)}
.bigidea{border-left:3px solid var(--rubric);background:var(--rubric-soft);padding:14px 16px;
  font-size:1rem;margin:0 0 22px}
.bigidea b{display:block;font-family:var(--mono);font-size:.66rem;letter-spacing:.16em;
  color:var(--rubric);margin-bottom:6px;font-weight:400}
.why{font-size:.875rem;color:var(--ink-2);margin:0 0 24px}
.arc{display:flex;flex-direction:column;gap:1px;background:var(--rule);border:1px solid var(--rule)}
.arc div{background:var(--paper);padding:11px 14px;display:grid;
  grid-template-columns:5rem 1fr auto;gap:12px;align-items:baseline}
.arc .v{font-family:var(--mono);font-size:.75rem;color:var(--rubric)}
.arc .b{font-size:.9rem}
.arc .p{font-size:.75rem;color:var(--ink-3);font-family:var(--mono);white-space:nowrap}
@media(max-width:640px){
  .arc div{grid-template-columns:1fr;gap:1px;padding:12px 14px}
  .arc .p{white-space:normal;color:var(--rubric)}
}

/* ── 课 ── */
.lesson[hidden]{display:none}
.lhead{padding:40px 0 8px;scroll-margin-top:calc(var(--bar) + 8px + max(env(safe-area-inset-top,0px),var(--cd-safe-top,0px)))}
.lhead .ref{font-family:var(--mono);font-size:.78rem;color:var(--rubric);letter-spacing:.06em}
.lhead h2{font-size:1.5rem;margin:6px 0 0}
section{padding:32px 0;border-bottom:1px solid var(--rule-soft)}
section:last-of-type{border-bottom:0}
h3.sh{font-size:.8rem;font-family:var(--mono);font-weight:400;letter-spacing:.16em;
  color:var(--ink-3);text-transform:uppercase;margin-bottom:15px}

.obj{display:flex;flex-direction:column;gap:1px;background:var(--rule);border:1px solid var(--rule)}
.obj div{background:var(--paper);padding:12px 14px;display:grid;grid-template-columns:3.6rem 1fr;gap:10px}
.obj b{font-family:var(--mono);font-size:.72rem;color:var(--rubric);font-weight:400;padding-top:3px}
.obj p{margin:0;font-size:.9rem;color:var(--ink-2)}

.struct{display:flex;flex-direction:column}
.struct div{display:grid;grid-template-columns:3.7rem 1fr;gap:12px;padding:10px 0;
  border-top:1px solid var(--rule-soft)}
.struct div:last-child{border-bottom:1px solid var(--rule-soft)}
.struct .v{font-family:var(--mono);font-size:.78rem;color:var(--ink-3);padding-top:3px;
  font-variant-numeric:tabular-nums}
.struct .s{font-size:.9rem}
.struct .r{font-size:.78rem;color:var(--ink-3);display:block;margin-top:2px}

/* ── 流程与问题 ── */
.seg{margin-bottom:28px}
.seg-h{display:flex;align-items:baseline;gap:10px;padding-bottom:8px;
  border-bottom:2px solid var(--kc);margin-bottom:15px}
.seg-h h4{font-size:1.06rem;color:var(--kc)}
.seg-h .min{font-family:var(--mono);font-size:.72rem;color:var(--ink-3);margin-left:auto}
.note{font-size:.84rem;color:var(--ink-2);background:var(--surface);padding:10px 13px;
  border-left:2px solid var(--rubric-line);margin-bottom:15px}
.note b{font-family:var(--mono);font-size:.62rem;letter-spacing:.14em;color:var(--rubric);
  font-weight:400;display:block;margin-bottom:3px}
.q{margin-bottom:18px}
.q-t{font-size:.97rem;display:flex;gap:8px;align-items:baseline}
.q-t .n{font-family:var(--mono);font-size:.72rem;color:var(--kc);flex:none;padding-top:2px}
.ind{margin-left:1.3rem}
@media(max-width:640px){.ind{margin-left:0}}
.q-meta{font-family:var(--mono);font-size:.66rem;color:var(--ink-3);letter-spacing:.08em;margin-top:4px}
.a{margin-top:8px;padding:10px 13px;background:var(--surface);font-size:.875rem;color:var(--ink-2)}
.a .lbl,.fu span,.pit .kind,.pit .resp b,.fc-h .ty,.fc-h .cf,.tier .lbl{
  display:inline-block;font-family:var(--mono);font-size:.64rem;letter-spacing:.1em;
  font-weight:400;color:var(--ink-3);border:1px solid var(--rule);background:none;
  padding:1px 8px;border-radius:99px;white-space:nowrap;vertical-align:1px}
.a .lbl{margin-bottom:5px}
.a .basis{font-family:var(--mono);font-size:.72rem;color:var(--ink-3);margin-top:8px;display:block}
.fu{margin-top:6px;font-size:.84rem;color:var(--ink-3)}
.fu span{margin-right:6px}
/* font-size 必须 >=1rem(16px)，否则 iOS 聚焦时会自动放大整页 */
textarea{display:block;width:100%;margin-top:8px;min-height:4.5rem;resize:vertical;
  background:var(--surface);border:1px solid var(--rule);color:var(--ink);
  font-family:var(--sans);font-size:1rem;line-height:1.7;padding:10px 12px;border-radius:3px}
textarea::placeholder{color:var(--ink-3)}

/* ── 偏差卡（不用表格，手机不必横拖）── */
.dq{border-left:3px solid var(--rubric);background:var(--surface);padding:12px 15px;
  margin:10px 0 14px;font-family:var(--serif);font-size:1.02rem;line-height:1.7}
.dq b{display:block;font-family:var(--mono);font-size:.64rem;letter-spacing:.14em;
  color:var(--ink-3);font-weight:400;margin-bottom:5px}
.dq .land{display:block;margin-top:10px;padding-top:10px;border-top:1px dashed var(--rule);
  font-size:.95rem;color:var(--ink-2)}
.dq .land b{color:var(--ink-3)}
ol.sk{margin:6px 0 14px;padding-left:1.3em}
ol.sk li{font-size:.9rem;margin-bottom:6px}
ol.sk i{display:block;font-style:normal;font-size:.84rem;color:var(--ink-2);margin-top:2px}
.pit{background:var(--surface);border-left:3px solid var(--rubric-line);padding:12px 14px;
  margin-bottom:10px}
.pit .said{font-size:.94rem;margin-bottom:8px}
.pit .kind{margin-left:7px}
.pit .resp{font-size:.875rem;color:var(--ink-2);padding-top:8px;border-top:1px dashed var(--rule)}
.pit .resp b{margin-bottom:4px}


/* ── 牧养预备（最高视觉优先级）── */
.care{border:2px solid var(--care);background:var(--care-bg);padding:16px 18px;margin-bottom:8px}
.care>.hd{font-family:var(--mono);font-size:.72rem;letter-spacing:.16em;color:var(--care);
  margin-bottom:10px;display:flex;align-items:center;gap:8px}
.care>.hd::before{content:"";width:7px;height:7px;border-radius:50%;background:currentColor;flex:none}
.care .sens{font-size:.94rem;margin:0 0 12px}
.care h5{font-family:var(--mono);font-size:.68rem;letter-spacing:.14em;color:var(--care);
  font-weight:400;margin:12px 0 5px;text-transform:uppercase}
.care p,.care li{font-size:.875rem;color:var(--ink-2);margin:0 0 6px}
.care ul{list-style:none;padding:0;margin:0}
.care li{padding-left:17px;position:relative}
.care li::before{content:"·";position:absolute;left:5px;color:var(--care);font-weight:700}
.pnote{font-size:.84rem;color:var(--ink-2);background:var(--care-bg);padding:9px 13px;
  border-left:2px solid var(--care);margin-bottom:15px}
.pnote b{font-family:var(--mono);font-size:.62rem;letter-spacing:.14em;color:var(--care);
  font-weight:400;display:block;margin-bottom:3px}


/* ── 事实核查表 ── */
.fc{border:1px solid var(--rule);border-radius:3px;margin-bottom:8px;overflow:hidden}
.fc-h{display:flex;gap:8px;align-items:baseline;padding:9px 12px;background:var(--surface);
  font-size:.9rem;flex-wrap:wrap}
.fc-h .cl{flex:1;min-width:12em;font-weight:500}
.fc-e{padding:8px 12px;display:flex;flex-wrap:wrap;gap:5px}
.fc-e span{font-family:var(--mono);font-size:.76rem;color:var(--ink-3);
  border:1px solid var(--rule);padding:1px 8px;border-radius:99px}
.fc-n{padding:0 12px 9px;font-size:.82rem;color:var(--ink-3)}

/* ── 分级 ── */
.tier{border-left:4px solid var(--tc);padding:12px 15px;background:var(--surface);margin-bottom:10px}
.tier .lbl{margin-bottom:6px}
.tier h4{font-size:.97rem;margin-bottom:6px}
.tier .pos{font-size:.85rem;color:var(--ink-2);margin:3px 0}
.tier .pos em{font-style:normal;font-family:var(--mono);font-size:.72rem;color:var(--ink-3)}
.tier .script{font-size:.85rem;color:var(--ink-2);margin-top:8px;padding-top:8px;
  border-top:1px dashed var(--rule)}
.tier .script b{font-family:var(--mono);font-size:.62rem;letter-spacing:.14em;color:var(--tc);
  font-weight:400;display:block;margin-bottom:3px}

/* ── 词 / 背景 / 经文 ── */
.kw{background:var(--surface);padding:13px 15px;margin-bottom:10px}
.kw .s{font-family:var(--serif);font-size:1rem}
.kw .o{font-family:var(--mono);font-size:.78rem;color:var(--rubric);margin-left:8px}
.kw .g{font-size:.82rem;color:var(--ink-3);margin:2px 0 6px}
.kw .w{font-size:.875rem;color:var(--ink-2);margin:0}
ul.plain{list-style:none;padding:0;margin:0}
ul.plain li{font-size:.875rem;color:var(--ink-2);padding-left:17px;position:relative;margin-bottom:8px}
ul.plain li::before{content:"—";position:absolute;left:0;color:var(--rubric)}
.ctxp{font-size:.9rem;color:var(--ink-2)}
.xref{display:flex;flex-direction:column}
.xref div{display:grid;grid-template-columns:6rem 1fr;gap:12px;padding:9px 0;
  border-top:1px solid var(--rule-soft);font-size:.875rem}
.xref div:last-child{border-bottom:1px solid var(--rule-soft)}
.xref .r{font-family:var(--mono);font-size:.78rem;color:var(--rubric)}
.xref .p{color:var(--ink-2)}
.xref .aloud{font-family:var(--mono);font-size:.64rem;color:var(--ink-3);letter-spacing:.1em}
@media(max-width:640px){.xref div{grid-template-columns:1fr;gap:2px}}

.selfapp{border:1px dashed var(--rubric-line);padding:14px 15px;background:var(--rubric-soft)}
.selfapp b{font-family:var(--mono);font-size:.7rem;letter-spacing:.14em;color:var(--rubric);
  font-weight:400;display:block;margin-bottom:6px}
.selfapp p{font-size:.875rem;color:var(--ink-2);margin:0 0 8px}

footer{padding:36px 0 56px;font-size:.82rem;color:var(--ink-3);border-top:1px solid var(--rule)}
.savebar{font-family:var(--mono);font-size:.75rem}
button.clear{font-family:var(--mono);font-size:.75rem;color:var(--ink-3);background:none;
  border:0;cursor:pointer;padding:6px 0;text-decoration:underline}
button.clear:hover{color:var(--rubric)}

/* ── 只准上下，不准左右 ── */
html,body{overflow-x:hidden;overscroll-behavior-x:none}
body{overflow-wrap:anywhere;word-break:break-word}
.q-t span,.mark,.struct .s,.xref .p,.tier .pos,.fc-h .cl,.a,.ans{min-width:0}
.fc-e span{white-space:normal}
.scroller{touch-action:pan-x}

@media(prefers-reduced-motion:reduce){*{transition:none!important}}
"""

KIND_COLOR = {
    "观察": "var(--obs)", "解释": "var(--exp)", "神学综合": "var(--thg)", "应用": "var(--app)",
}
KIND_SHOW = {"观察", "解释", "神学综合", "应用"}
TIER_COLOR = {"A": "var(--rubric)", "B": "var(--app)", "C": "var(--obs)"}
TIER_NAME = {"A": "A 级 · 必守", "B": "B 级 · 呈现各方", "C": "C 级 · 不裁决"}


def q_block(q, lid, qid, color, bid=None, seen=None, sk=None):
    o = [f'<div class="q"><div class="q-t"><span class="n" style="--kc:{color}">{qid}</span>'
         f'<span>{esc(q["text"])}</span></div><div class="ind">']
    if sk and q.get("serves") is not None and q["serves"] < len(sk):
        o.append(f'<div class="q-meta leader-only">服务于 {q["serves"]+1} · '
                 f'{esc(sk[q["serves"]]["ask"])}</div>')
    meta = " · ".join(x for x in [q.get("difficulty"), q.get("applicationDimension")] if x)
    if meta:
        o.append(f'<div class="q-meta">{esc(meta)}</div>')
    if q.get("expectedAnswer"):
        o.append('<div class="a leader-only"><span class="lbl">预期</span>'
                 + esc(q["expectedAnswer"]))
        if q.get("textualBasis"):
            o.append(f'<span class="basis">依据 · {basis(q["textualBasis"], bid, seen)}</span>')
        o.append("</div>")
    for f in q.get("followUps", []):
        o.append(f'<div class="fu leader-only"><span>追问</span>{esc(f)}</div>')
    o.append(f'<textarea class="member-only" data-k="{lid}-{qid}" '
             f'placeholder="写下你的答案…"></textarea>')
    o.append("</div></div>")
    return "".join(o)


def basis(t, bid=None, seen=None):
    """「依据／对照」整段就是出处，所以放开「只认本课那几章」的限制——
    写 31:19 也该能点开，虽然本课讲的是 35 章。"""
    return SC.linkify(esc(t), bid, seen) if bid else esc(t)


def lesson_html(L, idx, bid=None, seen=None):
    lid = L["id"]
    p = L["passage"]
    ref = f'{p["book"]} {p["start"]["chapter"]}:{p["start"]["verse"]}-{p["end"]["verse"]}'
    o = [f'<div class="lesson" id="L{idx}" role="tabpanel"{"" if idx == 0 else " hidden"}><div class="wrap">']

    o.append(f'<div class="lhead"><div class="ref">第 {L["orderInSeries"]} 课 · {esc(ref)}</div>'
             f'<h2>{esc(L["title"])}</h2></div>')
    dq = L.get("drivingQuestion")
    if dq:
        o.append(f'<div class="dq"><b>今晚要弄清的</b>{esc(dq["ask"])}'
                 f'<span class="land leader-only"><b>落点 · 不要提前说</b>{esc(L["bigIdea"])}</span></div>')
        if dq.get("why"):
            o.append(f'<div class="note leader-only"><b>为什么问这一句</b>{esc(dq["why"])}</div>')
    sk = L.get("skeleton") or []
    if sk:
        o.append('<section class="leader-only"><h3 class="sh">路线（不当众宣布）</h3><ol class="sk">')
        for k in sk:
            n = f'<i>{esc(k["note"])}</i>' if k.get("note") else ""
            o.append(f'<li><b>{esc(k["ask"])}</b>{n}</li>')
        o.append("</ol></section>")

    pc = L.get("pastoralCare")
    if pc:
        o.append('<section class="leader-only"><div class="care"><div class="hd">带组前必读 · 牧养预备</div>'
                 f'<p class="sens">{esc(pc["sensitivity"])}</p>'
                 f'<h5>会前必须做</h5><p>{esc(pc["advanceNotice"])}</p>'
                 '<h5>现场纪律</h5><ul>'
                 + "".join(f"<li>{esc(b)}</li>" for b in pc["boundaries"]) + "</ul>")
        if pc.get("referral"):
            o.append(f'<h5>转介与跟进</h5><p>{esc(pc["referral"])}</p>')
        o.append("</div></section>")

    o.append(f'<section><h3 class="sh">主旨句</h3><div class="bigidea">{esc(L["bigIdea"])}</div>')
    ob = L["objectives"]
    o.append('<h3 class="sh" style="margin-top:26px">三层目标</h3><div class="obj">'
             + "".join(f'<div><b>{k}</b><p>{esc(ob[v])}</p></div>'
                       for k, v in [("知道", "head"), ("感受", "heart"), ("去做", "hands")])
             + "</div></section>")

    if L.get("structure"):
        o.append('<section><h3 class="sh">结构</h3><div class="struct">')
        for s in L["structure"]:
            r = f'<span class="r">{esc(s["rationale"])}</span>' if s.get("rationale") else ""
            o.append(f'<div><span class="v">{esc(s["verses"])}</span>'
                     f'<span class="s">{esc(s["summary"])}{r}</span></div>')
        o.append("</div></section>")

    ctx = L.get("context", {})
    if ctx.get("historicalBackground") or ctx.get("immediate"):
        o.append('<section class="leader-only"><h3 class="sh">上下文与背景</h3>')
        if ctx.get("immediate"):
            o.append(f'<p class="ctxp">{esc(ctx["immediate"])}</p>')
        if ctx.get("book"):
            o.append(f'<p class="ctxp">{esc(ctx["book"])}</p>')
        if ctx.get("historicalBackground"):
            o.append('<ul class="plain">'
                     + "".join(f"<li>{esc(b)}</li>" for b in ctx["historicalBackground"])
                     + "</ul>")
        o.append("</section>")

    if L.get("keyWords"):
        o.append('<section class="leader-only"><h3 class="sh">关键词</h3>')
        for k in L["keyWords"]:
            orig = f'<span class="o">{esc(k.get("original",""))} {esc(k.get("transliteration",""))}</span>' \
                if k.get("original") else ""
            o.append(f'<div class="kw"><div><span class="s">{esc(k["surface"])}</span>{orig}</div>'
                     f'<div class="g">{esc(k["gloss"])}</div>'
                     f'<p class="w">{esc(k["whyItMatters"])}</p></div>')
        o.append("</section>")

    o.append('<section><h3 class="sh">流程</h3>')
    kind_total = {}
    for seg in L["flow"]:
        if seg["kind"] in KIND_SHOW:
            kind_total[seg["kind"]] = kind_total.get(seg["kind"], 0) + 1
    kind_seen = {}
    for seg in L["flow"]:
        if seg["kind"] not in KIND_SHOW:
            continue
        kind_seen[seg["kind"]] = kind_seen.get(seg["kind"], 0) + 1
        c = KIND_COLOR[seg["kind"]]
        label = esc(seg["kind"])
        if kind_total[seg["kind"]] > 1:
            label += f' · 第 {kind_seen[seg["kind"]]} 轮'
        o.append(f'<div class="seg" style="--kc:{c}"><div class="seg-h"><h4>{label}</h4>'
                 + '</div>')
        if seg.get("pastoralNote"):
            o.append(f'<div class="pnote leader-only"><b>牧养提醒</b>{esc(seg["pastoralNote"])}</div>')
        if seg.get("leaderNote"):
            o.append(f'<div class="note leader-only"><b>带领提示</b>{esc(seg["leaderNote"])}</div>')
        for i, q in enumerate(seg.get("questions", []), 1):
            # 同一课里可能有两个同名环节（例如两轮观察），编号必须带上环节序号，
            # 否则 data-k 会重复，组员的答案会互相覆盖
            tag = f"{seg['kind'][:2]}{i}" if kind_seen[seg["kind"]] == 1 \
                else f"{seg['kind'][:2]}{kind_seen[seg['kind']]}-{i}"
            o.append(q_block(q, lid, tag, c, bid, seen, sk))
        o.append("</div>")
    o.append("</section>")

    if L.get("crossReferences"):
        o.append('<section><h3 class="sh">平行经文</h3><div class="xref">')
        for x in L["crossReferences"]:
            aloud = '<span class="aloud">现场读</span> ' if x.get("readAloud") else ""
            o.append(f'<div><span class="r">{esc(x["ref"])}</span>'
                     f'<span class="p">{aloud}{esc(x.get("purpose") or x.get("why", ""))}</span></div>')
        o.append("</div></section>")


    if L.get("factChecks"):
        o.append('<section class="leader-only"><h3 class="sh">事实核查 · 可数的必须可列</h3>'
                 '<p class="ctxp" style="margin-bottom:14px">这些是组员当场能翻圣经核对的断言。'
                 '现场被质疑时，一起数比坚持自己对更有说服力；数错了就认。</p>')
        for fc in L["factChecks"]:
            cls = {"经文明说": "cf-say", "已核": "cf-chk", "推算": "cf-est"}[fc["confidence"]]
            o.append(f'<div class="fc"><div class="fc-h"><span class="cl">{esc(fc["claim"])}</span>'
                     f'<span class="ty">{esc(fc["type"])}</span>'
                     f'<span class="cf {cls}">{esc(fc["confidence"])}</span></div>'
                     '<div class="fc-e">'
                     + "".join(f"<span>{esc(e)}</span>" for e in fc["evidence"]) + "</div>")
            if fc.get("note"):
                o.append(f'<div class="fc-n">{esc(fc["note"])}</div>')
            o.append("</div>")
        o.append("</section>")

    if L.get("pitfalls"):
        o.append('<section class="leader-only"><h3 class="sh">预判偏差与回应</h3>')
        for pf in L["pitfalls"]:
            kind = f'<span class="kind">{esc(pf["type"])}</span>' if pf.get("type") else ""
            o.append(f'<div class="pit"><div class="said">「{esc(pf["misreading"])}」{kind}</div>'
                     f'<div class="resp"><b>现场回应</b>{esc(pf["response"])}</div></div>')
        o.append("</section>")

    if L.get("disputedIssues"):
        o.append('<section class="leader-only"><h3 class="sh">争议议题分级</h3>')
        for d in L["disputedIssues"]:
            t = d["tier"]
            o.append(f'<div class="tier" style="--tc:{TIER_COLOR[t]}">'
                     f'<div class="lbl">{TIER_NAME[t]}</div><h4>{esc(d["issue"])}</h4>')
            for pos in d.get("positions", []):
                o.append(f'<p class="pos">{esc(pos["view"])} <em>{esc(pos["basis"])}</em></p>')
            if d.get("leaderScript"):
                o.append(f'<div class="script"><b>回应示例</b>{esc(d["leaderScript"])}</div>')
            o.append("</div>")
        o.append("</section>")

    if L.get("leaderSelfApplication"):
        o.append('<section class="leader-only"><div class="selfapp"><b>带领者的自我应用</b>'
                 f'<p>{esc(L["leaderSelfApplication"])}</p>'
                 f'<textarea data-k="{lid}-self" placeholder="我在神面前的回应（写给自己）"></textarea>'
                 "</div></section>")

    o.append("</div></div>")
    return "".join(o)


def build(series_dir, dest):
    jdir = Path(series_dir) / "json"
    S = json.loads((jdir / "series.json").read_text(encoding="utf-8"))
    lessons = [json.loads((jdir / f).read_text(encoding="utf-8")) for f in S["lessons"]]

    home = f'<a class="home" href="{HOME}">‹ 目录</a>' if HOME else ""
    if len(lessons) > 1:
        tabs_html = ('<div class="seg-ctl tabs" role="tablist">' + "".join(
            f'<button role="tab" aria-selected="{"true" if i==0 else "false"}" '
            f'aria-controls="L{i}" data-i="{i}">第 {i+1} 课</button>'
            for i in range(len(lessons))) + "</div>")
    else:
        tabs_html = ""   # 单课不需要切换栏
    home = f'<a class="home" href="{HOME}">‹ 目录</a>' if HOME else ""

    seen = {}
    lessons_html = "".join(
        SC.linkify_html(lesson_html(L, i, SC.FULL.get(L["passage"]["book"]), seen),
                        SC.FULL.get(L["passage"]["book"]), seen,
                        SC.span_chapters(L["passage"]))
        for i, L in enumerate(lessons))
    # 系列层的文字也要能点出处（这些地方现在都写了书名，所以不用 default_book）
    S_ = lambda t: SC.linkify(esc(t), None, seen)
    arc = "".join(f'<div><span class="v">{S_(a["verses"])}</span>'
                  f'<span class="b">{S_(a["beat"])}</span>'
                  f'<span class="p">{esc(a["point"])}</span></div>' for a in S.get("arc", []))
    refs = SC.payload(seen)

    # 不外链任何字体：全部用系统自带中文字体，断网 / 受限网络下也能正常显示
    head = f"""<title>{esc(S["title"])}查经</title>
<style>{CSS}{refui.css(refui.DOC)}</style>"""

    body = f"""
<div class="doc">
<div class="top"><div class="wrap">
  {home}<div class="mark">{esc(S["title"])}<span> ·</span> 查经</div>
  <div class="seg-ctl viewsw" role="group" aria-label="视图">
    <button data-view="leader" aria-pressed="true">详细</button>
    <button data-view="member" aria-pressed="false">简化</button>
  </div>
  <div class="seg-ctl fsw" role="group" aria-label="字号">
    <button id="fsm" aria-label="缩小字号">A−</button>
    <button id="fsp" aria-label="放大字号">A+</button>
  </div>
  {tabs_html}
</div></div>

<header class="hero"><div class="wrap">
  <p class="eyebrow">归纳法 · {len(lessons)} 课</p>
  <h1>{esc(S["title"])}</h1>
  <p class="sub">{S_(S.get("subtitle", ""))}</p>
  <div class="bigidea"><b>整章主旨</b>{S_(S.get("bigIdea", ""))}</div>
  <p class="why">{S_(S.get("why", ""))}</p>
  {('<div class="arc">' + arc + '</div>') if arc else ''}
</div></header>

{lessons_html}

<footer><div class="wrap">
  <p><b>带领者</b>视图显示预期答案、回应示例、议题分级；<b>组员</b>视图隐藏答案，留出填写空间。</p>\n  <p>视图、课次、字号都会记住，下次打开还是你上次的设置。</p>
  <p class="savebar">你写的内容只存在这台设备的浏览器里 · <button class="clear" id="clr">清空我的笔记</button></p>
</div></footer>
</div>

<script>
const body=document.body;
body.dataset.view="leader";
document.querySelectorAll(".viewsw button").forEach(b=>{{
  b.onclick=()=>{{
    body.dataset.view=b.dataset.view;
    document.querySelectorAll(".viewsw button").forEach(x=>
      x.setAttribute("aria-pressed", String(x===b)));
    try{{localStorage.setItem("bs-view",b.dataset.view);}}catch(e){{}}
  }};
}});
try{{
  const v=localStorage.getItem("bs-view");
  if(v) document.querySelector(`.viewsw button[data-view="${{v}}"]`)?.click();
}}catch(e){{}}

const panels=[...document.querySelectorAll(".lesson")];
document.querySelectorAll('.tabs button').forEach(b=>{{
  b.onclick=()=>{{
    const i=+b.dataset.i;
    panels.forEach((p,j)=>p.hidden=(j!==i));
    document.querySelectorAll('.tabs button').forEach(x=>
      x.setAttribute("aria-selected", String(x===b)));
    document.querySelector(".doc").scrollTop=0;
    try{{localStorage.setItem("bs-tab-{esc(S["id"])}",String(i));}}catch(e){{}}
  }};
}});
try{{
  const ti=localStorage.getItem("bs-tab-{esc(S["id"])}");
  if(ti) document.querySelector(`.tabs button[data-i="${{ti}}"]`)?.click();
}}catch(e){{}}

/* 字号：四档，存本机 */
const FS=["s","m","l","xl"];
let fi=1;
try{{const v=localStorage.getItem("bs-fs"); if(v && FS.includes(v)) fi=FS.indexOf(v);}}catch(e){{}}
function applyFs(){{
  document.documentElement.dataset.fs=FS[fi];
  document.getElementById("fsm").disabled = fi===0;
  document.getElementById("fsp").disabled = fi===FS.length-1;
  try{{localStorage.setItem("bs-fs",FS[fi]);}}catch(e){{}}
}}
document.getElementById("fsm").onclick=()=>{{fi=Math.max(0,fi-1);applyFs();}};
document.getElementById("fsp").onclick=()=>{{fi=Math.min(FS.length-1,fi+1);applyFs();}};
applyFs();

const KEY="bs-notes-{esc(S["id"])}";
let notes={{}};
try{{notes=JSON.parse(localStorage.getItem(KEY))||{{}};}}catch(e){{}}
const areas=[...document.querySelectorAll("textarea[data-k]")];
areas.forEach(t=>{{
  if(notes[t.dataset.k]) t.value=notes[t.dataset.k];
  t.addEventListener("input",()=>{{
    notes[t.dataset.k]=t.value;
    try{{localStorage.setItem(KEY,JSON.stringify(notes));}}catch(e){{}}
  }});
}});
document.getElementById("clr").onclick=()=>{{
  if(!confirm("清空这个页面上你写的全部笔记？")) return;
  areas.forEach(t=>t.value="");
  notes={{}};
  try{{localStorage.removeItem(KEY);}}catch(e){{}}
}};
</script>
<script>window.__V={_j.dumps(refs, ensure_ascii=False, separators=(",", ":"))};window.__BIB={_j.dumps(BIBLE)};</script>
<script>{refui.JS}</script>"""

    dest = Path(dest)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(head + body, encoding="utf-8")
    print(f"已生成 {dest}  ({len(head+body):,} 字节，{len(lessons)} 课)")


if __name__ == "__main__":
    sd = ROOT / (sys.argv[1] if len(sys.argv) > 1 else "series/约翰福音05")
    out = sys.argv[2] if len(sys.argv) > 2 else ROOT / "web" / (Path(sd).name + ".html")
    build(sd, out)
