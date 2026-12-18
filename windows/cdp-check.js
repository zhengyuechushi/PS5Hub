// 用 CDP 连接 PS5Hub WebView2 窗口，核对：页面标题、版本行、localStorage 里迁移过来的入口。
// 运行前设 PS5HUB_CDP_PORT=9229 启动 exe。
const port = process.env.PS5HUB_CDP_PORT || '9229';
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function getJson(url) {
  const r = await fetch(url);
  return r.json();
}
async function main() {
  let targets = [];
  for (let i = 0; i < 30; i++) {
    try {
      targets = await getJson(`http://127.0.0.1:${port}/json/list`);
      if (targets.length) break;
    } catch (e) { }
    await sleep(500);
  }
  console.log('targets=' + targets.length + ' ' + targets.map(t => t.type + ':' + t.title).join(' | '));
  const page = targets.find(t => t.type === 'page');
  if (!page) { console.log('NO_PAGE'); process.exit(1); }
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  let id = 0; const pending = new Map();
  ws.onmessage = ev => {
    const m = JSON.parse(ev.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
  };
  await new Promise(r => ws.onopen = r);
  const evalJs = async expr => {
    const my = ++id;
    const p = new Promise(r => pending.set(my, r));
    ws.send(JSON.stringify({ id: my, method: 'Runtime.evaluate', params: { expression: expr, returnByValue: true, awaitPromise: true } }));
    const m = await p;
    return m.result && m.result.result ? m.result.result.value : ('ERR ' + JSON.stringify(m));
  };
  console.log('title=' + await evalJs('document.title'));
  console.log('url=' + await evalJs('location.href'));
  console.log('ver=' + await evalJs("(document.getElementById('verLine')||{}).textContent||''"));
  console.log('h1=' + await evalJs("(document.querySelector('.empty h3')||{}).textContent||''"));
  console.log('ip=' + await evalJs("(document.getElementById('ipInput')||{}).value||''"));
  console.log('localStorage_keys=' + await evalJs("Object.keys(localStorage).join(',')"));
  console.log('cfg=' + await evalJs("(function(){try{var d=JSON.parse(localStorage.getItem('ps5hub.v1')||'{}');return JSON.stringify({ip:d.ip,entries:(d.entries||[]).length,names:(d.entries||[]).map(function(e){return e.name})})}catch(e){return 'ERR '+e.message}})()"));
  console.log('nativeBridge=' + await evalJs("typeof window.PS5Native"));
  // 自己调一次扫描接口，确认 WebView2 内部 fetch 本地服务正常
  console.log('scan=' + await evalJs("(async function(){var r=await fetch('/api/scan?ports=8799&ip=127.0.0.1');var d=await r.json();return JSON.stringify({ok:d.ok,hosts:(d.hosts||[]).length,titles:(d.hosts||[]).map(function(h){return h.ports[0].title})})})()"));
  ws.close();
}
main().catch(e => { console.error('FAIL ' + e.stack); process.exit(1); });
