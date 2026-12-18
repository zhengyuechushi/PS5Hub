// v1.0.19 验收：排序、配置路径、返回键钩子、标签收缩（CDP 驱动 WebView2）
// 用法：PS5HUB_CDP_PORT=9229 启动 PS5Hub.exe
const port = process.env.PS5HUB_CDP_PORT || '9229';
const sleep = ms => new Promise(r => setTimeout(r, ms));
(async () => {
  let t = [];
  for (let i = 0; i < 30; i++) { try { t = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json(); if (t.length) break; } catch (e) { } await sleep(500); }
  const pg = t.find(x => x.type === 'page'); if (!pg) { console.log('NO_PAGE'); process.exit(1); }
  const ws = new WebSocket(pg.webSocketDebuggerUrl); let id = 0; const pend = new Map();
  ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && pend.has(m.id)) { pend.get(m.id)(m); pend.delete(m.id); } };
  await new Promise(r => ws.onopen = r);
  const send = (method, params) => new Promise(r => { const my = ++id; pend.set(my, r); ws.send(JSON.stringify({ id: my, method, params: params || {} })); });
  const ev = async expr => { const m = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true }); if (m.result && m.result.exceptionDetails) return 'EXC ' + JSON.stringify(m.result.exceptionDetails).slice(0, 300); return m.result && m.result.result ? m.result.result.value : JSON.stringify(m); };
  console.log('title=' + await ev('document.title'));
  console.log('ver=' + await ev("(document.getElementById('verLine')||{}).textContent||''"));
  console.log('tabs=' + await ev("JSON.stringify(Array.from(document.querySelectorAll('#tabbar .tab')).map(function(t){var r=t.getBoundingClientRect();return {name:t.title,port:(t.querySelector('.t-port')||{}).textContent,up:!t.querySelector('.dead'),w:Math.round(r.width)}}))"));
  console.log('cfgPing=' + await ev("fetch('/api/ping').then(r=>r.json()).then(d=>JSON.stringify(d))"));
  console.log('openDrawer=' + await ev("(function(){document.getElementById('btnManage').click();return JSON.stringify({drawer:document.getElementById('drawer').classList.contains('show'),cfg:document.getElementById('cfgPath').textContent})})()"));
  console.log('backHook=' + await ev("(function(){var a=window.__ps5hubBack();var b=window.__ps5hubBack();return JSON.stringify({first:a,second:b,drawer:document.getElementById('drawer').classList.contains('show')})})()"));
  // 备份用户配置，注入 14 个连通入口 + 3 个离线入口测试标签收缩；ip 置空避免探测改写
  const orig = await ev("localStorage.getItem('ps5hub.v1')");
  await ev("(function(){var d=JSON.parse(localStorage.getItem('ps5hub.v1')||'{}');var e=[];for(var i=0;i<17;i++){e.push({id:'t'+i,name:'长名字插件示例 v'+(i+1)+'.0',port:10000+i,up:i<14,hits:17-i,lastAt:1000+i,pinned:i===3,icon:'',iconOk:false,host:'',nameAuto:true})}d.ip='';d.entries=e;localStorage.setItem('ps5hub.v1',JSON.stringify(d));location.reload();})()");
  await sleep(1800);
  for (const w of [1164, 900, 600, 420, 360]) {
    await send('Emulation.setDeviceMetricsOverride', { width: w, height: 740, deviceScaleFactor: 1, mobile: w <= 600 });
    await sleep(350);
    console.log('w=' + w + ' ' + await ev("JSON.stringify((function(){var tabs=Array.from(document.querySelectorAll('#tabbar .tab'));var bar=document.getElementById('tabbar');var first=tabs[0],last=tabs[tabs.length-1];var clipped=[];tabs.forEach(function(t){var tr=t.getBoundingClientRect();var p=t.querySelector('.t-port');var d=t.querySelector('.dead');var pr=p?p.getBoundingClientRect():null;var dr=d?d.getBoundingClientRect():null;if(pr&&(pr.left<tr.left-0.5||pr.right>tr.right+0.5))clipped.push('port:'+t.title);if(dr&&(dr.left<tr.left-0.5||dr.right>tr.right+0.5))clipped.push('dot:'+t.title);});var widths=tabs.slice(0,3).map(function(t){return Math.round(t.getBoundingClientRect().width)});return {tabCount:tabs.length,firstWidths:widths,minW:Math.round(Math.min.apply(null,tabs.map(function(t){return t.getBoundingClientRect().width}))),maxW:Math.round(Math.max.apply(null,tabs.map(function(t){return t.getBoundingClientRect().width}))),scrollW:bar.scrollWidth,clientW:bar.clientWidth,clipped:clipped.slice(0,3)}})())"));
  }
  await send('Emulation.clearDeviceMetricsOverride');
  // 恢复用户配置
  await ev("(function(){var o=" + JSON.stringify(orig) + ";if(o)localStorage.setItem('ps5hub.v1',o);else localStorage.removeItem('ps5hub.v1');location.reload();})()");
  await sleep(1200);
  console.log('restored=' + await ev("(function(){var d=JSON.parse(localStorage.getItem('ps5hub.v1')||'{}');return JSON.stringify({entries:(d.entries||[]).length,ip:d.ip})})()"));
  ws.close();
})().catch(e => { console.error('FAIL', e); process.exit(1); });
