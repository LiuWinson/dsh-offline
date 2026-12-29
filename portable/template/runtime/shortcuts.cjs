'use strict';
const fs = require('node:fs');
const p = require('node:path');
const {execFileSync}=require('node:child_process');
let home;
const root=fs.realpathSync(p.join(__dirname,'..'));
const quote = s=> '"'+s.replace(/\\/g,'\\\\\\\\').replace(/["$\x60]/g,c=>'\\\\'+c).replace(/%/g,'%%')+'"';
const entry=[
  '[Desktop Entry]','Type=Application','Name=DeepSeek Harness @N@',
  'Comment=启动或重新打开本机 DeepSeek Harness @N@',
  'Exec=/bin/bash '+quote(p.join(root,'start.sh')),
  'Terminal=true','StartupNotify=false','Categories=Development;Utility;',
  'Icon='+p.join(root,'runtime/desktop.svg').replace(/\\/g,'\\\\'),
  'X-DSH-Portable=centos7-portable.@N@',''
].join('\n');
function inside(s) {
  const r=p.relative(home,s);
  return !r.startsWith('..'+p.sep) && r!=='..' && !p.isAbsolute(r);
}
function shortcut(dir,bname) {
  dir=fs.realpathSync(dir);
  if (dir!==root && !inside(dir)) return false;
  for(const n of [bname,bname+'-portable']){
    const f=p.join(dir,n+'.desktop');
    try {
      if (fs.existsSync(f)) {
        const st=fs.lstatSync(f);
        if(!st.isFile() || st.uid!==process.getuid() || st.size>8192 || fs.readFileSync(f,'utf8')!==entry) continue;
      } else {
        const fd=fs.openSync(f,'wx',0o700);
        try{fs.writeFileSync(fd,entry)}catch(e){try{fs.unlinkSync(f)}catch{}throw e}finally{fs.closeSync(fd)}
      }
      fs.chmodSync(f,0o700);
      console.log('启动入口  '+f);
      return true;
    } catch {}
  }
  return false;
}
shortcut(root,'DeepSeek Harness @N@');
if (process.env.DSH_LOCAL_ONLY==='1') {
  console.log('已选择仅使用安装目录中的启动入口。');
  process.exit(0);
}
try { home=fs.realpathSync(process.env.HOME) } catch {
  console.log('无法使用个人桌面，请从安装目录启动。');
  process.exit(0);
}
const xdg=process.env.XDG_DATA_HOME || p.join(home,'.local/share');
try{
  if(p.isAbsolute(xdg) && inside(xdg)){
    const dir=p.join(xdg,'applications');
    fs.mkdirSync(dir,{recursive:true,mode:0o700});
    shortcut(dir,'dsh-centos7-v@N@');
  }
}catch{}
let desktop='';
try{desktop=execFileSync('xdg-user-dir',['DESKTOP'],{timeout:3000,encoding:'utf8',stdio:['ignore','pipe','ignore']}).trim()}catch{}
const dirs=desktop ? [desktop] : [p.join(home,'Desktop'),p.join(home,'桌面')];
let desktopOk=false;
for(const dir of dirs){
  try{
    if(!p.isAbsolute(dir) || !fs.statSync(dir).isDirectory() || fs.realpathSync(dir)===home) continue;
    if(shortcut(dir,'DeepSeek Harness @N@')){desktopOk=true;break;}
  }catch{}
}
if(!desktopOk) console.log('未创建桌面图标。可从安装目录启动。');
