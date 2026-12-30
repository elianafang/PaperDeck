# PaperDeck for Linux

Linux 测试版与 macOS 共用投稿页面读取脚本，桌面看板与 Windows 共用布局和数据模型。系统托盘、窗口、凭据、通知和官网会话使用 GTK、WebKitGTK 和 Linux 桌面服务。

## 安装

推荐 Debian 13 或 Ubuntu 24.04 的图形桌面。以下以官网下载的 1.2.29 为例，请在下载目录执行命令，其他版本请替换文件名。安装软件需要系统授权，使用时请以普通用户运行。

```sh
sudo apt install ./PaperDeck-1.2.29-r2-linux-all.deb
paperdeck
```

也可使用解压版，先安装系统依赖。若其他发行版使用不同的软件包名，请选择对应的 GTK 3 和 WebKitGTK 4.1 运行库及 Python GObject 绑定。

```sh
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1 python3-cryptography python3-secretstorage gir1.2-ayatanaappindicator3-0.1 fonts-noto-cjk
mkdir -p PaperDeck
tar -xzf PaperDeck-1.2.29-r2-linux-all.tar.gz -C PaperDeck
./PaperDeck/paperdeck
```

## 桌面

- 从右上角「···」打开设置，切换独立窗口和桌面小组件。两种模式共用一份投稿及设置。双击品牌名缩略或展开，拖动标题栏移动，拖右下角调大小，双击右下角恢复自动大小。
- 侧栏有两种独立卡片，可同时显示。投稿总览有小号和中号，中号显示会议与期刊分布。投稿明细有中号和大号，按勾选顺序显示 2 或 5 篇，留空自动选择。拖动卡片标题可移动位置。
- 关闭主窗口后留在后台刷新。点击应用图标重新打开。系统托盘可显示或隐藏窗口、调整模式、刷新、打开设置和退出。部分 GNOME 桌面需启用 AppIndicator 扩展才能看到托盘。
- 快捷键为 Ctrl+, 打开设置、Ctrl+R 刷新、Ctrl+M 缩略或展开、Ctrl+W 隐藏、Ctrl+Q 退出。Wayland 下由桌面环境决定层级和位置，无法保证自动靠边、固定在壁纸层或恢复原坐标。
- 在设置里选择 15、30、60、120 分钟或仅手动。已保存的账号可以分别控制启动刷新，选择仅手动时也停用启动刷新。应用须保持运行。桌面通知只提示平台与变化类型，不发送标题和稿号。首次同步不集中提示历史稿件。Elsevier 还需单独勾选通知。

## 连接投稿

- 在「连接投稿平台」打开官网，完成登录，进入作者页后点「读取投稿」。OpenReview、IEEE、Springer Nature、Taylor & Francis、Wiley、Microsoft CMT、Frontiers 可在设置中添加多账号及备注。每个账号使用独立会话。机构登录、ORCID 和额外验证由本人完成。
- ScholarOne（试用）支持六个 BMJ 期刊快捷入口，也可填写 mc.manuscriptcentral.com 上的期刊首页。首次登录后进入 Author → Submitted Manuscripts，点击「读取投稿」。请逐页导入，刷新会复用有效会话。期刊未提供的评审人数以「—」表示。
- BMJ 可按稿号查询或用 ORCID 查看跨刊历史。Elsevier 按稿号和通讯作者姓名查询，保留原始修订后缀。复查间隔至少一小时，部分查询需要在官方页面验证。
- 应用密码保护账号编辑器。自动登录依赖已解锁的 Secret Service 密钥环。无可用密钥环时仍可使用本机加密文件，重启后需先在账号设置中解锁一次，普通看板和手动登录无需解锁。
- 右键稿件可临时删除或永久排除。换机时从设置导出 JSON，在另一端合并导入。备份可能包括论文标题和备注，请妥善保管。不会导出账号密码或登录会话。

## 本地数据和升级

本地数据位于 XDG 数据目录下的 paperdeck，通常为 ~/.local/share/paperdeck。卸载不会自动删除此目录。此测试版没有 Linux 线上更新源，通过本地包升级。发布页及更新日志可从设置查看。

## 源码构建

在项目根目录执行 `python3 -B clients/linux/build.py /tmp/paperdeck-out`。构建仅使用 Python 标准库，不需要 npm，产出与 CPU 架构无关的 Debian 包和解压包。运行时使用发行版提供的对应架构依赖。测试见同目录的 tests。

## 离线验证

在安装了运行依赖、Xvfb、Openbox、xauth 和 D-Bus 的隔离测试用户下执行。先安装要验证的 Debian 包，或把 PD_APP 改成解压目录。下列命令从项目根目录运行，桌面测试会打开模拟官网窗口，不需要真实账号。

```sh
export PD_APP=/usr/share/paperdeck PD_ISOLATED=1
python3 -B clients/linux/tests/test_core.py
dbus-run-session -- xvfb-run -a -s '-screen 0 1366x900x24' sh -c '
  export XDG_RUNTIME_DIR=$(mktemp -d) HOME=$(mktemp -d)
  openbox >/dev/null 2>&1 &
  LIBGL_ALWAYS_SOFTWARE=1 python3 -B clients/linux/tests/desktop_smoke.py
'
```

仅在独立的测试密钥环已解锁时运行 `python3 -B clients/linux/tests/session.py`。脚本会写入一条临时记录，重新打开验证后清除。其余测试使用模拟密钥环。
