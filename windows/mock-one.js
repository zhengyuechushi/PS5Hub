// 单端口 mock 插件页：node mock-one.js <port> <title>
const http = require('http');
const port = parseInt(process.argv[2], 10);
const title = process.argv[3] || ('Mock ' + port);
http.createServer((req, res) => {
  if (req.url === '/favicon.ico') {
    res.writeHead(200, { 'Content-Type': 'image/x-icon' });
    res.end(Buffer.from([0, 0, 1, 0, 1, 0, 16, 16, 0, 0, 1, 0, 32, 0, 104, 4, 0, 0, 22, 0, 0, 0, 0, 0, 0, 0]));
    return;
  }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end('<!doctype html><meta charset="utf-8"><title>' + title + '</title><body>' + title + '</body>');
}).listen(port, '127.0.0.1', () => console.log(title + ' on ' + port));
setTimeout(() => process.exit(0), 600000);
