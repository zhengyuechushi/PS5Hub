// 排序/断连验收工具（v1.0.22）。用法：node sort-test.js <cmd> [args]
// cmd: dump | inject | order | click <index> | restore
// dump/restore 用磁盘文件保存备份，避免任何情况下丢用户配置。
const fs = require('fs');
const path = require('path');
const port = process.env.PS5HUB_CDP_PORT || '9229';
const sleep = ms => new Promise(r => setTimeout(r, ms));
const BACKUP = path.join(process.env.TEMP, 'ps5hub_sort_backup.json');

async function connect() {
  let t = [];
  for (let i = 0; i < 40; i++) {
    try { t = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json(); if (t.length) break; } catch (e) { }
    await sleep(400);
  }
  const pg = t.find(x => x.type === 'page');
  if (!pg) throw new Error('NO_PAGE');
  const ws = new WebSocket(pg.webSocketDebuggerUrl);
  let id = 0; const pend = new Map();
  ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id && pend.has(m.id)) { pend.get(m.id)(m); pend.delete(m.id); } };
  await new Promise(r => ws.onopen = r);
  const ev = async expr => {
    const my = ++id; const pr = new Promise(r => pend.set(my, r));
    ws.send(JSON.stringify({ id: my, method: 'Runtime.evaluate', params: { expression: expr, returnByValue: true, awaitPromise: true } }));
    const m = await pr;
    if (m.result && m.result.exceptionDetails) return 'EXC ' + JSON.stringify(m.result.exceptionDetails).slice(0, 200);
    return m.result && m.result.result ? m.result.result.value : JSON.stringify(m);
  };
  return { ws, ev };
}

const ORDER = "JSON.stringify(Array.from(document.querySelectorAll('#tabbar .tab .t-name')).map(function(n){return n.textContent}))";
const CFG = "(function(){var d=JSON.parse(localStorage.getItem('ps5hub.v1')||'{}');return JSON.stringify({ip:d.ip,n:(d.entries||[]).length,list:(d.entries||[]).map(function(e){return e.name+':'+e.port+':up='+e.up+':hits='+e.hits})})})()";

(async () => {
  const cmd = process.argv[2];
  const { ws, ev } = await connect();

  if (cmd === 'dump') {
    const raw = await ev("localStorage.getItem('ps5hub.v1')");
    fs.writeFileSync(BACKUP, raw, 'utf8');
    console.log('backup saved chars=' + raw.length + ' -> ' + BACKUP);
    console.log('config=' + await ev(CFG));
  } else if (cmd === 'inject') {
    // A:10, B:5, C:20 —— C 次数最高，启动时应排第一
    await ev(`(function(){
      var d = JSON.parse(localStorage.getItem('ps5hub.v1')||'{}');
      d.ip='127.0.0.1'; d.scanned=true;
      d.entries=[
        {id:'d1',name:'Mock Plugin A',port:18801,up:true,hits:10,lastAt:1000,pinned:false,icon:'',iconOk:false,host:'127.0.0.1',nameAuto:true},
        {id:'d2',name:'Mock Plugin B',port:18802,up:true,hits:5,lastAt:900,pinned:false,icon:'',iconOk:false,host:'127.0.0.1',nameAuto:true},
        {id:'d3',name:'Mock Plugin C',port:18803,up:true,hits:20,lastAt:800,pinned:false,icon:'',iconOk:false,host:'127.0.0.1',nameAuto:true}
      ];
      localStorage.setItem('ps5hub.v1', JSON.stringify(d)); location.reload();
    })()`);
    await sleep(2500);
    console.log('注入后顺序=' + await ev(ORDER));
    console.log('注入后配置=' + await ev(CFG));
  } else if (cmd === 'order') {
    console.log('顺序=' + await ev(ORDER));
    console.log('配置=' + await ev(CFG));
  } else if (cmd === 'click') {
    const idx = parseInt(process.argv[3], 10);
    await ev(`document.querySelectorAll('#tabbar .tab')[${idx}].click()`);
    await sleep(parseInt(process.argv[4] || '1200', 10));
    console.log('点击第' + idx + '个后顺序=' + await ev(ORDER));
    console.log('点击后配置=' + await ev(CFG));
  } else if (cmd === 'restore') {
    const raw = fs.existsSync(BACKUP) ? fs.readFileSync(BACKUP, 'utf8') : '';
    await ev('localStorage.setItem("ps5hub.v1", ' + JSON.stringify(raw) + ')');
    await ev('location.reload()');
    await sleep(2500);
    console.log('已还原配置=' + await ev(CFG));
    console.log('还原后顺序=' + await ev(ORDER));
  } else {
    console.log('unknown cmd');
  }
  ws.close();
})().catch(e => { console.error('FAIL', e.message); process.exit(1); });
