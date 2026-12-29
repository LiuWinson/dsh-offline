'use strict';
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {DatabaseSync} = require('node:sqlite');
const {randomBytes} = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const db = new DatabaseSync(':memory:');
assert.equal(db.prepare('select 1 as ok').get().ok, 1);
db.close();
const tmp = fs.mkdtempSync(path.join(process.env.TMPDIR, 'probe-'));
fs.rmdirSync(tmp);
assert.equal(randomBytes(8).length, 8);
assert.equal(execFileSync(process.execPath, ['-p','process.version'], {encoding:'utf8'}).trim(),process.version);
console.log('Node.js', process.version, '· SQLite、临时目录、随机数、子进程正常');

// Only test our own loopback listener. The Web server will bind independently.
const http = require('node:http');
const host = '127.0.0.1';
const port = Number(process.argv[2] || 0);
const server = http.createServer((_req, res) => {
  res.writeHead(204, {Connection: 'close'});
  res.end();
});
let finished = false;
function done(err) {
  if (finished) return;
  finished = true;
  clearTimeout(deadline);
  if (server.listening) {
    server.close();
    server.closeAllConnections();
  }
  if (!err) {
    console.log('本机 HTTP 监听与访问正常。' + (port ? '已检查指定端口。' : '启动时将重新自动分配空闲端口。'));
    return;
  }
  console.error('本机 HTTP 检查失败', err.code || err.message);
  if (err.code === 'EADDRINUSE') console.error('指定端口已被占用。请在程序目录中运行 env DSH_PORT=0 bash start.sh 自动分配端口。');
  if (err.code === 'EACCES' || err.code === 'EPERM') console.error('本机监听权限受限，请联系管理员确认。');
  process.exitCode = 1;
}
const deadline = setTimeout(() => done(new Error('本机连接超时')), 15000);
server.once('error', done);
server.listen(port, host, () => {
  const req = http.get({host, port: server.address().port, agent: false}, res => {
    res.resume();
    res.once('end', () => done(res.statusCode === 204 ? null : new Error('本机 HTTP 返回异常')));
    res.once('error', done);
  });
  req.once('error', done);
  req.setTimeout(10000, () => req.destroy(new Error('本机请求超时')));
});
