# DeepSeek Harness · CentOS 7 x86_64 离线安装包

[下载最新完整安装包](https://github.com/LiuWinson/dsh-offline/releases/latest) · [历史版本](https://github.com/LiuWinson/dsh-offline/releases) · [每日检查与构建记录](https://github.com/LiuWinson/dsh-offline/actions/workflows/dsh-linux.yml)

下载最新发行页中的一个 `.run` 文件，按原样传入个人可写、允许执行程序的工作目录。无需安装 Node.js 或使用 sudo。每个新版都有独立目录，不覆盖旧版的配置、会话和项目。以下用 V8 举例，请按发行页中的版本号替换。

```bash
# 首次安装并启动
bash dsh-centos7-x86_64-v8.run

# 以后启动
bash dsh-centos7-v8/start.sh
```

在同一台机器的图形桌面上使用。启动器检查 Firefox 128.0，必要时尝试在 tcsh/csh 中执行 `ma firefox/128.0`。服务只监听本机。手动打开时加 `--no-open`，把终端这次输出的完整登录链接粘贴到同机浏览器，勿分享链接。新任务默认使用标准模式。内网模型地址、凭据及工作区由使用者在本地配置。使用 DeepSeek 时选择 V4.1-Flash。

## 自动更新

每天北京时间 00:00，GitHub Actions 比较 [官方 npm latest](https://registry.npmjs.org/@deepseek-ai/dsh/latest) 与本仓库已发布的便携包。跟随正式版和编号 RC，其他渠道不会发布。也可在 Actions 页面手动运行。调度时间由 GitHub 决定，繁忙时可能推迟。

1. 只对更新的版本构建。版本号相同或回退时直接结束。
2. 从固定 SHA-256 的 V7 包取出私有 Node.js 24.24.0、兼容库和对应许可。启动器源码在 [portable/template](portable/template)。从官方 npm 获取新的应用及 Linux x64 glibc 依赖，禁用安装脚本，按锁文件校验源包完整性。保持精简版范围，不含 LibreOffice 引擎、浏览器、模型或用户数据。
3. 在无外部网络的 Linux 环境中以普通用户测试校验、安装、启动、登录页、停止和重复安装。该测试不连接真实模型，不能代替目标桌面的 Firefox 或企业模块测试。新上游若改变运行要求或登录方式，构建失败时上个可用版本继续保留。
4. 单独的发布任务创建草稿，核对三个附件的大小和 SHA-256 后才发布为 Latest。便携包的 Latest 标记与上游 RC 状态相互独立，发行标题中保留完整上游版本号。

### 保活与漏检恢复

[独立巡检任务](https://github.com/LiuWinson/dsh-offline/actions/workflows/dsh-watch.yml) 每天北京时间 00:47 和 12:47 检查当天主流程。没有成功记录且当前没有正在运行或排队的主任务时，自动补查一次。上游未更新也算检查成功。手动停用主任务后巡检会尊重该设置。

巡检首次运行时生成[最近 30 天检查记录](.github/dsh-status.md)，之后每隔至少 30 天刷新一次。只更新这份报告，不触发打包，也不创建发行版。报告提交用于降低[公开仓库连续 60 天无活动而暂停定时任务](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)的风险。

巡检只在主流程因长期无活动被停用时尝试恢复。如果 GitHub Actions 整体被关闭或两条工作流同时被停用，需要在 Actions 页面重新启用。手动运行巡检时勾选 `check_now` 可以立即请求一次版本检查。

---

## 历史 tar.gz 版说明

以下仅适用于旧的 proot 归档包。新版 `.run` 按上面的命令启动。

## 一句话

CentOS 7 的 glibc 是 2.17，装不了原生 dsh（它要求 Node.js ≥24.22.3，而官方 Node 24 二进制要 glibc ≥2.28）。
所以把一整套 **AlmaLinux 8 用户态 + Node.js v24.22.3 + @deepseek-ai/dsh 0.3.0-rc.4** 装进一个 tar 包搬进红区，
用 **proot**（用户态 chroot，纯 ptrace，不需要 root）在里面跑。**宿主系统一个文件都不改，也不用装任何东西。**

## 成品：一个包

| 项 | 值 |
|---|---|
| 文件 | `dsh-offline-0.3.0-rc.4.tar.gz` |
| GitHub Release | `https://github.com/LiuWinson/dsh-offline/releases/tag/v0.3.0-rc.4` |
| 解压后目录 | `dsh-offline-0.3.0-rc.4/` |

（整包 SHA256 以 Release 正文 / 同目录 `SHA256SUMS` 为准，下载后先核对。）

解出来是：

```
dsh-offline-0.3.0-rc.4/
├── dsh-rootfs.tar.gz   AlmaLinux 8 + Node v24.22.3 + dsh 0.3.0-rc.4
├── proot               v5.5.0 官方静态版（statically linked，for GNU/Linux 3.2.0）
├── dsh-setup.sh        init / start / stop / run / test / url
└── README.md           本说明
```

内含组件校验值（也可在 `SHA256SUMS` 里核对）：

```
f7bfa172e32764320f2b8fa820fb59115685ea2f2f758f2f787dae719e605142  dsh-rootfs.tar.gz
db185300a9daabbce86aca7632d8c7fdc4249f6f153171954013b70c5f491ec0  proot
```

## 红区端用法（普通用户，无需 root / 无需 Docker / 无需联网）

```bash
tar xzf dsh-offline-0.3.0-rc.4.tar.gz
cd dsh-offline-0.3.0-rc.4
chmod +x dsh-setup.sh

./dsh-setup.sh start
```

第一次 `start` 会自动解包 rootfs（约 2GB，1–3 分钟；在 `rootfs/` 里）并自检，然后后台启动 Web 服务。
等它打印：

```
== 启动成功。请用浏览器打开下面这个完整链接（含 ?token=，不要把链接发给别人）：

   http://10.1.2.3:3080/?token=...

   只开 http://10.1.2.3:3080/ 不带 token 会看到登录页。
```

把**带 `?token=` 的完整链接**复制到浏览器打开（在能访问这台机器 IP 的电脑/桌面浏览器上打开）。
0.3.0 起 `dsh web` 默认带启动 Token 登录：只输 IP 会看到 “Connect to this Host” 的 401 登录页。
每次重新启动都会换新 token，所以重启后要重新取链接：

```bash
./dsh-setup.sh url       # 再打印一次本次启动的登录链接
./dsh-setup.sh stop      # 停止
./dsh-setup.sh run       # 前台启动（当前终端直接看日志，Ctrl-C 停）
./dsh-setup.sh test      # 只跑 node / dsh --version 自检
```

**装在哪**：默认就装在脚本所在目录（你解包出来的那个目录），不写 `$HOME`。解包后：

```
dsh-offline-0.3.0-rc.4/
├── dsh-rootfs.tar.gz   原始包（init 成功后可以删，省 604MB）
├── proot
├── dsh-setup.sh
├── rootfs/             ← init 解出来的 1.7GB 运行时
├── home/               ← 会话 / 配置 / 密钥（容器内 /root/.dsh）
├── work/               ← 给 agent 干活的项目目录（容器内 /work）
└── logs/dsh.log        ← 后台启动日志（含带 token 的登录链接）
```

想换位置：`BASE=/data/dsh ./dsh-setup.sh init`，之后同一 `BASE` 再 `start`（或把整个目录 `mv` 过去再跑）。
默认要求该分区可执行（`noexec` 挂载会失败，脚本会提示换到 `/var/tmp/dsh` 之类的目录）。磁盘请留够 ~4GB。
卸载就是删掉这个目录，宿主不留任何东西。

### 网络 / 端口不通怎么办

- 默认取 `hostname -I` 的第一个 IPv4，绑 `PORT=3080`。想换：`PORT=3081 ./dsh-setup.sh start`。
- 3080 入站防火墙不放行（没 root 改不了）：
  ```bash
  HOST_IP=127.0.0.1 ./dsh-setup.sh start
  ```
  再在能 SSH 到这台机器的电脑上做隧道：
  ```bash
  ssh -L 3080:127.0.0.1:3080 你@这台机
  ```
  然后浏览器打开日志里打印的 `http://127.0.0.1:3080/?token=...` 链接。proot 与宿主共用网络命名空间，不需要端口映射。
- 链接里的 token 等于一次登录凭证（会换 30 天有效的 cookie）；不要发给别人。

## 第一次进 Web UI 要做的三件事

1. **Choose workspace / 选择工作区**：选 `/work`（就是宿主目录里的 `work/`）。
2. **设置 → 模型**（Settings → Models）：点“添加模型提供商”→ 选 **自定义模型 API**。
   - Provider ID：小写、永久，例如 `corp-gw`
   - 基础 URL / API 地址：内网模型网关，**优先写 IP**，例如 `http://10.1.2.3:8000/v1`
   - API 协议：OpenAI Chat Completions / OpenAI Responses / Anthropic Messages / Gemini API —— **必须和网关实际协议一致**（OpenAI 兼容网关多数是 `openai-completions`）
   - 凭据：填 API Key（只写保存；存在 `home/.credentials.yaml`）
   - 模型：点“获取可用模型”，或直接手动加模型 ID（“获取可用模型”需要网关支持列表端点，失败也可以手动填）
3. 保存后，在模型选择器里选刚才添加的模型，就可以开聊了。Key 也可以写在 `home/.env`：`DEEPSEEK_API_KEY=...`（留空时作环境变量后备）。
   `cordis.patch.yml` 的高级字段见包内 `rootfs/.../@deepseek-ai/dsh/docs/user/guide/providers.zh.md`。

## 实测情况（2026-12-23）

在**真正的 CentOS 7.9.2009**（`uname -r` = `3.10.0-1160.el7.x86_64`，SELinux enforcing，云镜像跑在 QEMU 纯软件模拟
的测试虚机里）上用**普通用户 qa（uid 1000，非 root）** 从 tar 包走了一遍：

- `init` 自检输出 `v24.22.3` / `0.3.0-rc.4`，`test` 同样通过；
- `start` 打印带 token 的链接，并成功监听 IP:3080；
- 用 curl 访问该链接：`303` 且设置登录 cookie；再带 cookie 访问 `/`：`200`、页面标题 `DeepSeek Harness`（49,543 字节）；
- 在 proot 里用 node-pty 真的 forkpty 出一个 shell：`PROOT_PTY_OK`、`/dev/pts/0`；
- `stop` 后 proot/node 无残留。

更早一轮还在 RHEL 8.10 构建机上用普通用户 winson + proot 完整做过同样验证（init / test / start / token 登录 / 200 / pty / stop）。
**没有**在你们的具体红区机器上测过；第一次进红区请先跑 `./dsh-setup.sh test` 确认有那两行版本号，再看 `start` 的链接。

> 测试机是 QEMU TCG 纯软件模拟，启动比真实机器慢很多（约几分钟）；正常的 CentOS 7 物理机/虚机不需要这么久。

## 已知限制 / 注意

- **必须在 CentOS 7 的 3.10 内核上关闭 PRoot 的 seccomp 加速**：不关会 `proot: vpid 1: terminated with signal 11`（退出码 255）。
  `dsh-setup.sh` 已经默认 `export PROOT_NO_SECCOMP=1`；如果你手动跑 `proot`，自己带上这个环境变量。
- **红区无外网**：`web_search` / `web_fetch` 不可用；npm 装插件、插件市场不可用（需要联网）。读写文件、跑命令、改代码正常。
  模型必须走你们内网的网关/本机可连的模型服务。
- **proot 慢**：ptrace 转发，系统调用密集的活（编译、全盘扫描）慢 1.5–3 倍；日常对话/读写基本无感。
- **终端面板需要宿主 `/dev/pts` 已挂载**（正常 CentOS 7 的 systemd 都会挂 devpts）。若 `test` 期间发现
  `forkpty(3) failed` 或 /dev/pts 为空，需要请管理员 `mount -t devpts devpts /dev/pts`；普通用户挂不了。
- **不要**给 CentOS 7 升级 glibc 或往 `/usr/lib64` 塞新库 —— 会破坏宿主，审计上也麻烦。
- proot 不是安全沙箱：agent 的权限就是运行它的你本人。它绑定的目录只有 `work/` 和 `home/` 两个映射，但同一用户能读的东西它都能读。
- 这是非官方打包的「绿色版」：dsh 本身用 npm 安装，宿主系统包管理器完全没动。上游 dsh 发行版需要 Node ≥24.22.3 和 glibc ≥2.28，CentOS 7 原生满足不了，才用这层用户态。

## 这个包是怎么做出来的（复现用）

构建机：本机 VMware 里的 `EDA_IC_mate`（RHEL 8.10，内核 4.18，glibc 2.28）。脚本在本目录里。

1. 复用上一版（0.2.2-rc.5）用 `dnf --installroot` 做好的 AlmaLinux 8 最小用户态（`/opt/dsh-rootfs.tar.gz`）；
2. 官方 nodejs.org 下载 `node-v24.22.3-linux-x64.tar.xz`，核对官方 `SHASUMS256.txt` 的 SHA256 后解到 `rootfs/usr/local`；
3. chroot 里 `npm i -g --allow-scripts=@deepseek-ai/dsh-subprocess-local,koffi,node-pty,protobufjs @deepseek-ai/dsh@0.3.0-rc.4`（npm 11.19.1，registry=npm 镜像）；
4. **补 node-pty 的 Linux `spawn-helper`**：`node-pty@1.2.0-beta.15` 的 npm tarball 只带了 Linux 的 `pty.node`，没有 `prebuilds/linux-x64/spawn-helper`；用同目录 `src/unix/spawn-helper.cc` 以 gcc 编译（18,360 字节）放进 `prebuilds/linux-x64/` 并 755；
5. 清掉 `root/.dsh` 测试状态后 `tar czf` 成 `dsh-rootfs.tar.gz`（632,945,816 字节，SHA256 `f7bfa172...e605142`）；
6. proot 用官方 v5.5.0 静态版（SHA256 `db185300...f491ec0`，1,841,504 字节）。

关键脚本：[`vm-upgrade.sh`](vm-upgrade.sh)、[`vm-pack-rootfs.sh`](vm-pack-rootfs.sh)、[`dsh-setup.sh`](dsh-setup.sh)。
验证脚本：[`vm-proot-test.sh`](vm-proot-test.sh)、[`vm-centos7-prep.sh`](vm-centos7-prep.sh)、[`vm-centos7-web-test.sh`](vm-centos7-web-test.sh)。

历史版本（0.2.2-rc.5，旧包）保留在 `archive/` 和 GitHub 的 v0.2.2-rc.5 Release；请用本版。
