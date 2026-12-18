// 启动后的真实布局检查：WebView2 控件尺寸、可见性、splash 是否挡住、关键 UI 元素坐标。
// 用法：设 PS5HUB_CDP_PORT=9229 启动 PS5Hub.exe 后运行。
const port = process.env.PS5HUB_CDP_PORT || '9229';
const sleep = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  let targets = [];
  for (let i = 0; i < 30; i++) {
    try { targets = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json(); if (targets.length) break; } catch (e) { }
    await sleep(500);
  }
  const page = targets.find(t => t.type === 'page');
  if (!page) { console.log('NO_PAGE'); process.exit(1); }
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  let id = 0; const pending = new Map();
  ws.onmessage = ev => { const m = JSON.parse(ev.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } };
  await new Promise(r => ws.onopen = r);
  const evalJs = async expr => {
    const my = ++id;
    const p = new Promise(r => pending.set(my, r));
    ws.send(JSON.stringify({ id: my, method: 'Runtime.evaluate', params: { expression: expr, returnByValue: true, awaitPromise: true } }));
    const m = await p;
    return m.result && m.result.result ? m.result.result.value : ('ERR ' + JSON.stringify(m));
  };
  console.log(await evalJs(`JSON.stringify({
    innerW: innerWidth, innerH: innerHeight,
    outerW: outerWidth, outerH: outerHeight,
    dpr: devicePixelRatio,
    bodyBg: getComputedStyle(document.body).backgroundColor,
    topbar: (function(){var e=document.getElementById('topbar')||document.querySelector('header'); if(!e) return null; var r=e.getBoundingClientRect(); return {x:r.x,y:r.y,w:r.width,h:r.height}})(),
    scanBtn: (function(){var e=document.getElementById('btnScan'); if(!e) return null; var r=e.getBoundingClientRect(); return {x:r.x,y:r.y,w:r.width,h:r.height,text:e.textContent,disabled:e.disabled}})(),
    verLine: (function(){var e=document.getElementById('verLine'); if(!e) return null; var r=e.getBoundingClientRect(); return {x:r.x,y:r.y,w:r.width,h:r.height,text:e.textContent}})(),
    splash: (function(){var e=document.getElementById('splash'); return e?{display:getComputedStyle(e).display,text:e.textContent}:null})(),
    visibility: document.visibilityState,
    scrollH: document.documentElement.scrollHeight
  })`));
  ws.close();
})().catch(e => { console.error('FAIL', e); process.exit(1); });
