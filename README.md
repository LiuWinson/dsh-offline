# dsh-offline

DeepSeek Harness（dsh）离线部署包：在**不通网、没有 root 的 CentOS 7**（glibc 2.17 / kernel 3.10）上运行 dsh Web 版。

## 为什么需要它

dsh CLI 要求 Node >= 24.9，而官方 Node 24 的 Linux 二进制要求 glibc >= 2.28；CentOS 7 只有 2.17。
所以这里把一整套 AlmaLinux 8 用户态（glibc 2.28）+ Node v24.9.0 + `@deepseek-ai/dsh` 0.2.2-rc.5
打成 rootfs，用 proot（用户态 chroot，不需要 root）在 CentOS 7 上跑，**宿主系统不改一个文件**。

## 下载：只要一个包

[Releases](https://github.com/LiuWinson/dsh-offline/releases/latest) → `dsh-offline-0.2.2-rc.5.tar.gz`（约 592 MB）

```
dsh-offline-0.2.2-rc.5/
├── dsh-rootfs.tar.gz   AlmaLinux 8 + Node v24.9.0 + dsh 0.2.2-rc.5
├── proot               v5.5.0 静态二进制（for GNU/Linux 3.2.0+，与宿主 glibc 无关）
├── dsh-setup.sh        init / run / start / stop / test
└── README.md           本说明
```

## 装在哪：默认是**解包目录**，也可以指定任意目录

```bash
tar xzf dsh-offline-0.2.2-rc.5.tar.gz
cd dsh-offline-0.2.2-rc.5
chmod +x dsh-setup.sh

./dsh-setup.sh init        # 装进当前这个目录（不写 $HOME）
# 或者装到指定目录：
BASE=/data/dsh ./dsh-setup.sh init

./dsh-setup.sh run         # 浏览器开 http://<本机IP>:3080
# 或 ./dsh-setup.sh start  # 后台常驻，日志 <安装目录>/logs/dsh.log
```

装完的目录结构（`BASE` 指向的目录）：

```
<安装目录>/
├── rootfs/     解出来的 2.1G 运行时
├── home/       会话/配置/密钥（= 容器内 /root/.dsh）
├── work/       给 agent 干活的项目目录（= 容器内 /work）
├── logs/
├── proot
└── dsh-rootfs.tar.gz   init 之后可删，省 614MB
```

卸载 = 删掉这个目录。想换位置就重新 `BASE=/新目录 ./dsh-setup.sh init`。
`WORK`、`DSHHOME` 也可以单独覆盖。

进入 UI 后：工作区选 `/work` → Settings → Models → **自定义模型 API**，填内网网关的 Base URL、
协议（OpenAI Chat Completions / OpenAI Responses / Anthropic Messages / Gemini API）、凭据和模型 id。

## 校验

```
sha256(dsh-offline-0.2.2-rc.5.tar.gz) = 833217574b1671332faa581051af1c1f944b0a7ec5297ac0d29aab8e645028b2
sha256(dsh-rootfs.tar.gz)             = 86f2a054ce77611b75681b382bf22a7a7639564f20b77dfbb31226a0ac9129f0
```

## 说明

- proot v5.5.0 为官方静态构建，SHA256 与官方 `SHA256SUMS` 一致。
- 包内组件全部来自公开上游（AlmaLinux 8 / Node.js / npm 上的 dsh），不含任何公司数据。
- 内核 3.10 上的兼容性未在真机 CentOS 7 验证过，首次部署先跑 `./dsh-setup.sh test` 确认。