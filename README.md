# dsh-offline

DeepSeek Harness (dsh) 离线部署包：在**不通网、没有 root 的 CentOS 7**（glibc 2.17 / kernel 3.10）上运行 dsh Web 版。

## 为什么需要它

dsh CLI 要求 Node >= 24.9，而官方 Node 24 的 Linux 二进制要求 glibc >= 2.28；CentOS 7 是 2.17。
所以这里把一整套 AlmaLinux 8 用户态（glibc 2.28）+ Node v24.9.0 + `@deepseek-ai/dsh` 0.2.2-rc.5
打成 rootfs，用 proot（用户态 chroot，不需要 root）在 CentOS 7 上跑，宿主系统不作任何改动。

## 下载（Releases）

见 [Releases](https://github.com/LiuWinson/dsh-offline/releases) 页面：`dsh-rootfs.tar.gz`、`proot`、`dsh-setup.sh`。

rootfs SHA256: `86f2a054ce77611b75681b382bf22a7a7639564f20b77dfbb31226a0ac9129f0`

## 红区三步

```bash
mkdir -p ~/dsh && cd ~/dsh      # 放入 dsh-rootfs.tar.gz / proot / dsh-setup.sh
chmod +x dsh-setup.sh
./dsh-setup.sh init             # 解包 + 自检（打印 node -v / dsh --version）
./dsh-setup.sh run              # 浏览器开 http://<本机IP>:3080
```

进去后选工作区 `/work`，在 Settings → Models → 自定义模型 API 填内网网关。
完整说明见压缩包旁的 `README.md` 或本仓库同目录文档。

## 说明

- proot v5.5.0 官方静态二进制，`for GNU/Linux 3.2.0`，glibc 无关。
- 包内所有组件均为公开上游产物（AlmaLinux 8 / Node.js / npm 上的 dsh），不含任何公司数据。