DeepSeek Harness 便携版 V@N@   |   CentOS 7 x86_64   |   @VERSION@-centos7-portable.@N@
===============================================================================

安装只需要 dsh-centos7-x86_64-v@N@.run。请原样传入获准、可写、允许执行程序的工作目录。
建议预留 @SPACE@ GiB 和至少 @INODES@ 个可用文件名额，另留项目和会话空间。无需 sudo 或联网安装。

在 Firefox 所在机器的桌面终端，进入安装包所在目录，执行一次

  bash dsh-centos7-x86_64-v@N@.run

程序会校验、解压、自检、创建快捷方式并启动。若已具备执行权限且桌面允许，也可双击并
选“在终端中运行”。始终安装在 .run 旁的 dsh-centos7-v@N@/，从其他目录调用也一样。
临时解压、程序、配置和工作区均位于目标文件系统。不会自动回退到 HOME。
原有安装目录会保留。V@N@ 独立运行，不依赖旧版，
也不会自动复制旧密钥、项目或会话。相同位置再次运行 V@N@ 会保留已安装的 V@N@ 配置。
首次成功安装后，后续启动不需要 .run 文件。

以后点击桌面或应用菜单里的 DeepSeek Harness @N@，或在安装包所在目录运行

  bash dsh-centos7-v@N@/start.sh

仅监听本机 127.0.0.1，自动选择空闲端口。同一机器再次打开会复用本目录的服务。
请保留首次启动的终端，按 Ctrl+C 停止服务。浏览器关闭后再点图标即可重新打开。
首次双击若提示确认，请按照单位规定处理。个人桌面不可写时可用安装目录中的
DeepSeek Harness @N@.desktop 或 start.sh。除以下个人快捷方式外，安装器不向 HOME
解压其他内容。若不需要写入外部快捷方式，在安装时使用下面的命令

  env DSH_LOCAL_ONLY=1 bash dsh-centos7-x86_64-v@N@.run

首次连接内网模型

进入“设置 → 模型 → 添加模型提供商 → 自定义模型 API”，按内网网关选择协议。
OpenAI Chat Completions 的基础 URL 要去掉完整接口末尾的 /chat/completions，保留 /v1 等前缀。
Provider ID 可以填 intranet。按单位要求填写内网 Flash 模型 ID 和密钥，保存后新建任务，选中该模型。
使用 DeepSeek 时只选择 V4.1-Flash，不配置其他系列作为回退。
V@N@ 新任务默认使用“标准模式”。遇到 DSML 标记时请在新任务开始前检查模式。
可发“用一句话介绍 Linux”进行验证。标准模式支持文件和终端工具，请只打开获准的项目目录。
工作区默认位于 workspace/。配置、模型凭据和会话保存在 data/。请勿对外分享登录链接、
密钥或用过的目录。实际请求及所选上下文会发给配置的内网服务。

其他安装选项

  bash dsh-centos7-x86_64-v@N@.run --diagnose       查看目标和文件系统余量，不解压
  bash dsh-centos7-x86_64-v@N@.run --verify         只校验内置程序
  bash dsh-centos7-x86_64-v@N@.run --install-only   只安装
  bash dsh-centos7-x86_64-v@N@.run --no-open        安装并启动，手动打开浏览器

需要自定义目录时，可用 env DSH_INSTALL_DIR="/绝对路径/新目录" bash dsh-centos7-x86_64-v@N@.run
父目录必须事先存在，目标请选择全新的目录名。V@N@ 不覆盖任何其他版本或未知目录。
遇到 Disk quota exceeded 时，先看安装时打印的实际目标，确认该位置的用户、组和项目配额，
再查看该位置的剩余空间和 inode。文件系统余量和个人配额可能不同。自检不访问模型。

日常排查（在 dsh-centos7-v@N@ 里面执行）

  bash start.sh --check                       运行时与本机 HTTP 自检
  bash start.sh --no-open                     打印完整登录链接
  bash start.sh --status                      查看本机运行状态
  bash start.sh --stop                        停止本安装目录的服务
  env DSH_PORT=13080 bash start.sh --no-open  在服务停止时指定端口

若未自动打开，请复制终端中 dsh web 的完整登录链接到同一台机器的 Firefox。
出现 Connection refused 时，先用 hostname 确认服务与浏览器位于同一机器。端口以本次输出为准。
遇到端口占用，请直接运行 bash start.sh。误按 Ctrl+Z 后可在原窗口用 fg 恢复。

Firefox 128.0 自动检查

图形桌面首次启动、再次运行、点击快捷方式都会检查当前 PATH 下的 firefox --version。
接受 128.0、128.0esr 和 128.0.x 维护版本。若版本命令无输出，会核对实际程序旁的
application.ini。若仍无版本信息，必须在 LOADEDMODULES 中找到完整的 firefox/128.0 条目，
并确认 firefox 命令可执行。不会把明确的其他版本当成 128.0。
未满足条件时，在带终端的 tcsh/csh 登录环境中执行 ma firefox/128.0，再次核对。
加载失败或复查不通过就停止自动启动，不会回退到其他浏览器。不会联网下载安装 Firefox。
模块环境仅用于本次浏览器进程。不会改动终端、登录脚本或系统默认浏览器。

  bash start.sh --check-firefox      单独验证检测、加载、复查流程，不启动浏览器或服务

如果自动切换未通过，但在日常 tcsh/csh 终端里能用 ma，请在安装目录的上一级执行

  source dsh-centos7-v@N@/start.csh

该入口直接使用当前窗口已有的 ma 和 firefox 别名，在子 Shell 里检查、切换、复查并打开。
不需要手动修改登录文件。不要用 bash 运行 .csh。自动切换不会修改原终端的 Firefox 版本。
若手动切换后仍检测不到 128.0，请检查本机提供的模块与实际版本。
浏览器使用当前安装目录内的 data/firefox-128.0-<标识>/，与其他 Firefox 的个人配置分开。
在同一机器上重新打开会复用专用配置。不要复制浏览器配置或向他人分享安装后的目录。
仅运行服务（--no-open 或无图形环境）、--install-only、--check、--status 和 --stop
都不会打开 Firefox 或加载模块。

启动器保留现有输入法设置，并尝试识别 IBus 或 Fcitx。若终端能输入中文而 Firefox 不能，
完全退出 Firefox，再从能输入中文的终端根据实际输入法选一行执行

  env GTK_IM_MODULE=ibus XMODIFIERS=@im=ibus bash start.sh
  env GTK_IM_MODULE=fcitx XMODIFIERS=@im=fcitx bash start.sh

如为 X11 桌面且 IBus 提供 XIM，可再尝试

  env GTK_IM_MODULE=xim XMODIFIERS=@im=ibus bash start.sh

如有系统库 cannot be preloaded 提示，请通过管理员核查预加载库。不要修改 /etc/ld.so.preload。
若接口使用内网 CA，可在 start.sh 旁放置获准的公开 PEM 证书 ca.pem，重启后生效。勿放私钥。
本包是基于官方 @deepseek-ai/dsh @VERSION@ 的非官方 Web 封装，自带 Node.js 24.24.0 和
私有兼容库，许可和来源见 licenses/。未内置模型、浏览器、LibreOffice 或内部配置。
CentOS 7 超出 Node.js 24 官方支持范围，受限命令仍取决于系统沙箱和权限。
自动登录会先打开私有临时文件，再从 127.0.0.1 的临时随机端口加载一次性跳转页。
成功访问后立即移除入口并关闭临时监听，未使用时约两分钟过期。浏览器命令行不传登录令牌。
如浏览器禁用图片或自动跳转，可运行 bash start.sh --no-open 获取完整登录链接。
登录成功后地址栏不再显示 token 属正常现象。若遇 Forbidden，请将本次终端输出中 dsh web
后面带 ?token= 的完整链接粘贴到同机 Firefox 地址栏，勿复制旧链接、截图或转发。
