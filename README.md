# dsh-offline

DeepSeek Harness（dsh）离线部署包：在**不通网、没有 root 的 CentOS 7**（glibc 2.17 / kernel 3.10）上运行 dsh Web 版。

## 为什么需要它

dsh CLI 要求 Node >= 24.9，而官方 Node 24 的 Linux 二进制要求 glibc >= 2.28；CentOS 7 只有 2.17。
所以这里把一整套 AlmaLinux 8 用户态（glibc 2.28）+ Node v24.9.0 + `@deepseek-ai/dsh` 0.2.2-rc.5
打成 rootfs，用 proot（用户态 chroot，不需要 root）在 CentOS 7 上跑，**宿主系统不改一个文件**。

## 下载：只要一个包

[Releases](https://github.com/LiuWinson/dsh-offline/releases/latest) → `dsh-offline-0.2.2-rc.5.tar.gz`（约 592 MB）

包内清单：

```
dsh-offline-0.2.2-rc.5/
├── dsh-rootfs.tar.gz   AlmaLinux 8 + Node v24.9.0 + dsh 0.2.2-rc.5
├── proot               v5.5.0 静态二进制（glibc 无关，for GNU/Linux 3.2.0+）
├── dsh-setup.sh        init / run / start / stop / test
└── README.md           完整说明
```

## 用法（红区 CentOS 7，普通用户即可）

```bash
tar xzf dsh-offline-0.2.2-rc.5.tar.gz
cd dsh-offline-0.2.2-rc.5
chmod +x dsh-setup.sh
./dsh-setup.sh init        # 解包 rootfs + 自检（打印 node -v / dsh --version）
./dsh-setup.sh run         # 浏览器开 http://<本机IP>:3080
# 或 ./dsh-setup.sh start  # 后台常驻，日志 ~/dsh/logs/dsh.log
```

进入 UI 后：选工作区 `/work` → Settings → Models → **自定义模型 API**，填内网网关的 Base URL、
协议（OpenAI Chat Completions / OpenAI Responses / Anthropic Messages / Gemini API）、凭据和模型 id。

## 校验

```
sha256(dsh-offline-0.2.2-rc.5.tar.gz) = c0f89338addd640efec969ba2cd156bc92d02e82b71dae560fa0e3278bd3f2ff
sha256(dsh-rootfs.tar.gz)             = 86f2a054ce77611b75681b382bf22a7a7639564f20b77dfbb31226a0ac9129f0
```

## 说明

- proot v5.5.0 为官方静态构建，SHA256 与官方 `SHA256SUMS` 一致；CentOS 7 上不依赖宿主 glibc。
- 包内组件全部来自公开上游（AlmaLinux 8 / Node.js / npm 上的 dsh），不含任何公司数据。
- 内核 3.10 上的兼容性未在真机 CentOS 7 验证过，首次部署先跑 `./dsh-setup.sh test` 确认。