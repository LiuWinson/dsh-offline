'use strict';
// A terminal is needed at login, not just for the final ma invocation.
// Only pass the fixed command to tcsh. Keep rc output, paths and terminal
// control sequences out of the web console. No passwords or token URLs.
const fs=require('node:fs');
const path=require('node:path');
const {spawn}=require('node:child_process');
const env={...process.env};
// The login PTY is short-lived. Give Firefox its own session, so it
// remains running even if it resets its signal handlers on startup.
if(process.argv[2]==='--launch'){
  const [bin,profile,uri]=process.argv.slice(3);
  if(!bin || !profile || !uri || !path.isAbsolute(profile) ||
      !/^file:\/\/\/[^\s\x00-\x1f\x7f]+$/.test(uri) || uri.includes('?token='))process.exit(2);
  const ff=spawn(bin,['--profile',profile,uri],{stdio:'ignore',env,detached:true});
  const startup=setTimeout(()=>{ff.unref()},650);
  ff.once('error',()=>{clearTimeout(startup);process.exitCode=4});
  ff.once('exit',(code,signal)=>{clearTimeout(startup);process.exitCode=signal||code!==0?4:0});
  return;
}

const shell=process.argv[2];
const check=env.DSH_FF_MODE==='--check';
const readyLine='DSH_FIREFOX_128_0_READY';
const script=path.join(__dirname,'open-browser.sh');
if(!['tcsh','csh'].includes(path.basename(shell)) ||
   env.DSH_FF_SCRIPT!==script || !['--check','--prepare'].includes(env.DSH_FF_MODE))process.exit(80);
let term;
try{
  const pty=require('../app/node_modules/node-pty');
  term=pty.spawn(shell,['-l'],{
    name:env.TERM && env.TERM!=='dumb'?env.TERM:'xterm',cols:240,rows:30,
    cwd:env.HOME && fs.existsSync(env.HOME)?env.HOME:path.dirname(__dirname),env
  });
}catch{
  // A restricted host may lack /dev/ptmx. Only retry if no command was sent.
  console.error('本机无法分配终端，改用普通登录 Shell 加载模块。');
  const p=spawn('/bin/bash',[script,env.DSH_FF_MODE,'pipe'],{env,stdio:'inherit'});
  p.on('error',()=>{process.exitCode=80});
  p.on('close',c=>{process.exitCode=c===null?80:c});
  return;
}
let ended=false,ready=false,unavailable=false,reported=false;
let pending='';
function cancel(){
  if(!ended)try{term.kill('SIGKILL')}catch{}
}
process.once('exit',cancel);
const timer=setTimeout(()=>{
  console.error('等待登录终端或 ma 超时，请在原终端使用 source 启动。');
  cancel();
},23000);
function onLine(line){
  if(line.includes('ma: Command not found') || line==='DSH_MA_NOT_FOUND')unavailable=true;
  if(line==='DSH_FF_AFTER=module'){
    reported=true;
    console.error('切换后版本命令无输出，已确认 LOADEDMODULES 含 firefox/128.0 且 firefox 命令可执行。');
  } else if(line==='DSH_FF_AFTER=missing'){
    reported=true;
    console.error('ma 执行后仍未找到可执行的 firefox 命令。');
  } else if(/^DSH_FF_AFTER=(?:[0-9]+(?:\.[0-9]+)*(?:esr)?|unknown)$/i.test(line)){
    reported=true;
    const version=line.slice('DSH_FF_AFTER='.length);
    console.error('执行 ma 后的 Firefox 版本为 '+(version==='unknown'?'未找到或无法识别':version)+'。');
  }
  if(line!==readyLine || ready || ended)return;
  ready=true;
  clearTimeout(timer);
  process.stdout.write(readyLine+'\n');
  if(!check){
    let data='';
    process.stdin.setEncoding('utf8');
    process.stdin.on('data',s=>{
      data+=s;
      if(data.length>4095)cancel();
    });
    process.stdin.on('end',()=>{
      if(ended)return;
      if(!/^file:\/\/\/[^\s\x00-\x1f\x7f]+\n$/.test(data) || data.includes('?token='))return cancel();
      term.write(data.slice(0,-1)+'\r');
    });
    process.stdin.on('error',cancel);
  }
}
term.onData(s=>{
  pending+=s;
  let i;
  while((i=pending.indexOf('\n'))>=0){
    onLine(pending.slice(0,i).replace(/\r/g,''));
    pending=pending.slice(i+1);
  }
  if(pending.length>8192)pending=pending.slice(-4096);
});
term.onExit(({exitCode,signal})=>{
  ended=true;
  clearTimeout(timer);
  process.stdin.pause();
  if(!ready){
    if(unavailable)console.error('新登录的 tcsh/csh 没有 ma 别名。可从原终端使用 source 启动。');
    else if(reported || exitCode===82)console.error('模块切换后仍未检测到 Firefox 128.0。');
    else console.error('登录终端没有完成 ma firefox/128.0。请在原终端检查模块环境。');
  }
  process.exitCode=ready && !signal && exitCode===0 ? 0 : 1;
});
// The post-module bash is exec'd in the same terminal and inherits the module's PATH.
term.write('ma firefox/128.0 && exec /bin/bash "$DSH_FF_SCRIPT" "$DSH_FF_MODE" after-ma || exit 81\r');
