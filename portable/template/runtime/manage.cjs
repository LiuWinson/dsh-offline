'use strict';
// Foreground controller. Only this Linux user's private Unix socket is used
// for re-entry. No PID files, exposed control ports, or persistent URL logs.
const fs = require('node:fs');
const path = require('node:path');
const {spawn}=require('node:child_process');
const net=require('node:net');
const {createHash}=require('node:crypto');
const {pathToFileURL}=require('node:url');
const {createInterface}=require('node:readline');
const root=path.resolve(__dirname,'..');
const scratch=path.join(root,'data','tmp');
const hostKey=createHash('sha256').update(require('node:os').hostname()).digest('hex').slice(0,20);
const sock='harness-'+hostKey+'.sock';
const nativeBrowser=process.argv[2]==='--via-tcsh';
if(nativeBrowser)console.log=console.error;
const mode=nativeBrowser?'open':(process.argv[2] || 'open'), port=process.argv[3] || '0';
const display=!!(process.env.DISPLAY || process.env.WAYLAND_DISPLAY);
const verbose=mode==='--no-open' || !display;
const login=/^http:\/\/127\.0\.0\.1:([1-9][0-9]{0,4})\/\?token=[a-zA-Z0-9_-]{43}$/;
const bad='无法访问本机控制通道。请检查安装目录权限以及同机已有服务。';
const ws=path.join(root,'workspace');
process.umask(0o077);
// Keep the verified Firefox environment alive while the web service starts.
// The parent and the web server never load workstation modules.
let opener;
function browserProfile(){
    const id=createHash('sha256').update(JSON.stringify([hostKey,root])).digest('hex').slice(0,20);
    const profile=path.join(root,'data','firefox-128.0-'+id);
    try{
      try{fs.mkdirSync(profile,{mode:0o700})}catch(e){if(e.code!=='EEXIST')throw e}
      const st=fs.lstatSync(profile);
      if(!st.isDirectory() || st.uid!==process.getuid() || (st.mode&0o077))throw Error('profile');
    }catch{
      console.error('Firefox 专用配置目录不可用。请检查安装目录的配额、所有者和访问权限。');
      process.exitCode=1;
      return null;
    }
    return profile;
}
function prepareBrowser(checkOnly){
  const env={...process.env};
  if(env.DSH_ORIG_PATH)env.PATH=env.DSH_ORIG_PATH;
  if(env.DSH_ORIG_TMPDIR)env.TMPDIR=env.DSH_ORIG_TMPDIR; else delete env.TMPDIR;
  for(const k of Object.keys(env))if(k.startsWith('DSH_'))delete env[k];
  delete env.NODE_EXTRA_CA_CERTS;
  // Name the Firefox profile per user installation and host. Do not reuse
  // an older Firefox's default session, or change its profile preferences.
  if(!checkOnly){
    const profile=browserProfile();
    if(!profile)return;
    env.DSH_FF_PROFILE=profile;
  }
  const proc=spawn('/bin/bash',[path.join(__dirname,'open-browser.sh'),checkOnly?'--check':'--prepare'],
    {env,cwd:root,stdio:['pipe','pipe','inherit'],detached:true});
  let ready=false,closed=false,handedOff=false,failed=false,reportFailure;
  function cancel(){
    proc.stdin.destroy();
    if(proc.pid && !closed && !handedOff){
      try {process.kill(-proc.pid,'SIGKILL')}catch{}
    }
  }
  process.once('exit',cancel);
  function fail(){
    if(failed)return;
    failed=true;
    console.error('未确认 Firefox 128.0。请在常用的 tcsh/csh 终端执行 ma firefox/128.0，再用 firefox --version 确认，然后从该终端重试。');
    if(!checkOnly){
      console.error('如果 ma 仅在当前 tcsh 里有效，进入本安装目录执行 source start.csh。');
      console.error('只启动本机服务可用 bash start.sh --no-open。');
    }
    process.exitCode=1;
  }
  const limit=setTimeout(()=>{if(!ready){fail();cancel()}},30000);
  proc.on('error',fail);
  proc.stdin.on('error',()=>{});
  proc.stdout.on('error',()=>{});
  proc.on('close',rc=>{
    closed=true;
    clearTimeout(limit);
    process.removeListener('exit',cancel);
    if(!ready || (checkOnly && rc!==0))fail();
    else if(handedOff && rc!==0)reportFailure();
  });
  createInterface({input:proc.stdout,crlfDelay:Infinity}).on('line',line=>{
    if(line!=='DSH_FIREFOX_128_0_READY' || ready || failed || closed)return;
    ready=true;
    clearTimeout(limit);
    if(checkOnly){proc.stdin.end();return;}
    // The helper must not keep a failed launch, stop, or reuse request alive.
    proc.unref();
    proc.stdin.unref();
    proc.stdout.unref();
    opener=(page,manual)=>{
      if(closed || proc.stdin.destroyed){manual();return;}
      reportFailure=manual;
      handedOff=true;
      proc.ref();
      proc.stdin.ref();
      proc.stdout.ref();
      proc.stdin.end(page+'\n');
    };
    start(0);
  });
}
if(mode==='--check-firefox'){prepareBrowser(true);return;}

process.chdir(scratch);
const info=fs.lstatSync(scratch);
if(!info.isDirectory() || info.uid!==process.getuid() || (info.mode & 0o077)) {
  console.error('data/tmp 必须是仅当前用户可访问的目录。');
  process.exit(1);
}
const pages=new Set();
let api,child,url,ending=false;
const pending=new Map();
function cleanup(){
  for(const expire of [...pages])expire();
}
process.on('exit',cleanup);
function jumpHtml(target){
  // Targets are generated locally and contain only the literal loopback
  // authority, digits, and constrained base64url characters.
  return '<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="referrer" content="no-referrer"><meta http-equiv="refresh" content="0;url='+target+'"><title>DeepSeek Harness</title><p><a rel="noreferrer" href="'+target+'">打开本机 DeepSeek Harness</a></p></html>';
}
// A file: -> http: navigation can be cross-site. Serve one intermediate
// document on 127.0.0.1. Its navigation to DSH is same-site. Do not change
// any of the upstream origin, authentication or cookie checks.
async function pageFor(u) {
  if(!login.test(u) || ending)throw Error('login unavailable');
  const {randomUUID,randomBytes}=require('node:crypto');
  const name=path.join(scratch,'open-'+hostKey+'-'+randomUUID()+'.html');
  const ticket='/'+randomBytes(32).toString('base64url');
  const origin=new URL(u).origin;
  let authority,used=false,timer,created=false,expired=false;
  const server=require('node:http').createServer({headersTimeout:5000,requestTimeout:6000},(req,res)=>{
    res.setHeader('Connection','close');
    res.setHeader('Cache-Control','no-store');
    res.setHeader('Referrer-Policy','no-referrer');
    res.setHeader('Content-Security-Policy',"default-src 'none'; img-src "+origin+"; base-uri 'none'; form-action 'none'; frame-ancestors 'none'");
    res.setHeader('X-Frame-Options','DENY');
    res.setHeader('X-Content-Type-Options','nosniff');
    if(used || expired || ending || req.method!=='GET' || req.url!==ticket ||
        req.headers.host!==authority || req.socket.remoteAddress!=='127.0.0.1' ||
        (req.headers['sec-fetch-dest'] && req.headers['sec-fetch-dest']!=='document')){
      res.writeHead(404).end();
      return;
    }
    used=true;
    res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});
    // Firefox 128 can mark the final 303 navigation as cross-site even
    // when the initiating document was same-site. Let the browser receive
    // its HttpOnly cookie before navigating directly to the app's root.
    const html=jumpHtml(origin+'/').replace('</html>','<img alt="" hidden referrerpolicy="no-referrer" src="'+u+'"></html>');
    res.end(html);
    expire();
  });
  server.maxConnections=12;
  server.setTimeout(6000,s=>s.destroy());
  function expire(){
    if(expired)return;
    expired=true;
    clearTimeout(timer);
    pages.delete(expire);
    server.close();
    if(created)try{fs.unlinkSync(name)}catch{}
  }
  try {
    await new Promise((resolve,reject)=>{
      server.once('error',reject);
      server.listen(0,'127.0.0.1',resolve);
    });
    server.on('error',expire);
    server.unref();
    if(ending || !child || child.exitCode!==null || child.signalCode)throw Error('launch stopped');
    authority='127.0.0.1:'+server.address().port;
    const fd=fs.openSync(name,'wx',0o600);
    created=true;
    try{fs.writeFileSync(fd,jumpHtml('http://'+authority+ticket))}finally{fs.closeSync(fd)}
    pages.add(expire);
    timer=setTimeout(expire,120000).unref();
    return pathToFileURL(name).href;
  } catch(e) {expire();throw e}
}

async function describe(action){
  if (action==='--status') return {info:url?'running  '+new URL(url).origin:'starting  正在启动'};
  if (action==='--stop') return {info:'已向本机服务发送停止请求。'};
  if(ending) return {error:'服务正在退出，请稍后重试。'};
  const out={url};
  if(action==='open'){try {out.page=await pageFor(url)} catch {}}
  return out;
}
function show(out,reuse){
  if(out.error){console.error(out.error);process.exitCode=1;return;}
  if(out.info){console.log(out.info);return;}
  if(!login.test(out.url)) {console.error(bad);process.exitCode=1;return;}
  if(reuse) console.log('正在使用本机已启动的 DeepSeek Harness。');
  else console.log('服务已启动。请保留此终端，按 Ctrl+C 停止。浏览器关闭后可再点启动入口。');
  if(verbose || process.stdout.isTTY){
    console.log('以下链接仅供本机登录，请勿转发或截图。');
    console.log('dsh web: '+out.url);
  }
  if(verbose)return;
  const manual=()=>{
    console.warn('无法自动打开浏览器。请把以上完整登录链接粘贴到同机 Firefox 128.0。');
    if(!process.stdout.isTTY){
      const z=spawn('zenity',['--text-info','--title=DeepSeek Harness','--width=760','--height=200'],{stdio:['pipe','ignore','ignore']});
      z.on('error',()=>{}); z.stdin.on('error',()=>{});
      z.stdin.end('请复制完整链接至本机 Firefox 128.0，切勿外发。\n\n'+out.url);
    }
  };
  if(!out.page)return manual();
  opener(out.page,manual);
}
async function finish(c,action) {
  c.end(JSON.stringify(await describe(action))+'\n');
}
function stop(){
  if(ending)return;
  ending=true;
  cleanup();
  if(child && child.exitCode===null && !child.signalCode) child.kill('SIGTERM');
}
function handle(c){
  c.on('error',()=>{});
  c.on('close',()=>pending.delete(c));
  c.setTimeout(5000,()=>c.destroy());
  let inp='';
  c.on('data',chunk=>{
    inp+=chunk;
    if(inp.length>60) return c.destroy();
    if(!inp.includes('\n'))return;
    c.pause();
    c.setTimeout(0);
    const action=inp.trim();
    if(!['open','--no-open','--status','--stop'].includes(action))return c.destroy();
    if(action==='--stop'){finish(c,action);stop();return;}
    if(action==='--status' || url) finish(c,action);
    else pending.set(c,action);
  });
}
function begin(){
  for(const f of fs.readdirSync('.')){
    if(f.startsWith('open-'+hostKey+'-') && f.endsWith('.html'))try{fs.unlinkSync(f)}catch{}
  }
  console.log('正在启动 DeepSeek Harness，仅允许本机访问…');
  console.log('首次使用请在「设置 → 模型」添加内网接口。新任务默认使用标准模式。');
  const cli=path.join(root,'app/node_modules/@deepseek-ai/dsh/lib/bin.js');
  child=spawn(path.join(root,'bin/node'),[cli,'web','--host','127.0.0.1','--port',port,'--no-open'],
    {cwd:ws,stdio:['ignore','pipe','inherit']});
  for(const sig of ['SIGTERM','SIGINT','SIGHUP'])process.on(sig,stop);
  child.on('error',()=>console.error('启动失败，请先运行 bash start.sh --check。'));
  createInterface({input:child.stdout,crlfDelay:Infinity}).on('line',line=>{
    if(line.startsWith('dsh web: ')){
      const v=line.slice('dsh web: '.length).trim();
      if(login.test(v) && !url && !ending){
        url=v;
        describe(verbose?'--no-open':'open').then(out=>{if(!ending)show(out,false)});
        for(const [c,action] of pending) finish(c,action);
        pending.clear();
      }else if(!login.test(v)) console.error('未识别本机登录链接，请核对程序版本。');
    } else console.log(line);
  });
  child.on('close',(code,sig)=>{
    for(const c of pending.keys()) c.destroy();
    pending.clear();
    api.close();
    cleanup();
    if(!ending && (code || sig || !url)){
      console.error('服务已退出。若提示 EADDRINUSE，请运行 env DSH_PORT=0 bash start.sh。');
      process.exitCode=1;
    } else console.log('本机服务已停止。');
  });
}
function client(n){
  let before;
  try{before=fs.lstatSync(sock)}catch{}
  if(before && (!before.isSocket() || before.uid!==process.getuid()))throw new Error(bad);
  const remote=net.createConnection(sock);
  let text='',connected=false;
  remote.on('connect',()=>{connected=true;remote.write((verbose && mode==='open'?'--no-open':mode)+'\n');});
  remote.on('data',b=>{text+=b;if(text.length>16384)remote.destroy();});
  remote.on('end',()=>{
    try{show(JSON.parse(text),true);}catch{console.error('服务已中断，请重新启动。');process.exitCode=1;}
  });
  remote.on('error',err=>{
    if(connected || !['ENOENT','ECONNREFUSED'].includes(err.code) || n>=8){
      console.error(bad);process.exitCode=1;return;
    }
    if(mode==='--stop'||mode==='--status'){console.log('stopped  本机服务未运行。');return;}
    if(before && err.code==='ECONNREFUSED' && n>=2){
      try{const current=fs.lstatSync(sock);
        if(current.isSocket() && current.ino===before.ino && current.ctimeMs===before.ctimeMs) fs.unlinkSync(sock);
      }catch{}
    }
    setTimeout(()=>start(n+1),160);
  });
}
function start(n){
  if(mode==='--stop'||mode==='--status'){client(n);return;}
  api=net.createServer(handle);
  api.on('error',err=>{
    if(err.code==='EADDRINUSE') client(n);
    else {console.error(bad);process.exitCode=1;}
  });
  api.listen(sock,begin);
}
if(nativeBrowser){
  const profile=browserProfile();
  if(profile){
    opener=(page,manual)=>{
      if(!/^file:\/\/\/[^\r\n]+$/.test(page))return manual();
      process.stdout.write(profile+'\n'+page+'\n');
    };
    start(0);
  }
}else if(mode==='open' && display)prepareBrowser(false);
else start(0);
