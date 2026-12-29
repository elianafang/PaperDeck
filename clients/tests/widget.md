# Windows 桌面小组件

首次打开默认显示桌面小组件。在「···」设置或系统托盘右键菜单中可切回普通窗口。两种模式共用原有 WebView2 和本机稿件。

- 拖动标题栏移动。拖动右下角调整展开尺寸，双击该角恢复自动尺寸。菜单中的「恢复自动大小」也可清除手动尺寸。
- 点左上角箭头切换详情和总览。缩略时点总数回到详情，点平台查看对应稿件，点作者身份或状态筛选。更多平台由「+N」指示，有未显示的异常时显示「!」。
- 展开后右键点击稿件，或进入「编辑投稿」点「删除」。临时删除的稿件下次从官网读到时会重新加入。永久删除需再次确认，本机后续刷新和导入备份都会跳过这条记录。两种操作都不会修改官网稿件。
- 点「−」隐藏到托盘。单击托盘图标显示或隐藏。需要退出进程时，从托盘菜单选择「退出 PaperDeck」。
- 缩略不透明度可选 60%、75%、90% 和 100%。鼠标移入或编辑设置时使用全不透明。
- 本机的 desktop-widget.json 只存窗口模式、位置、手动大小、缩略状态及不透明度。关闭或隐藏窗口不会清除账号。

## 隔离验证

在 clients 目录运行，STAGE 为准备好 .NET SDK、.NET Framework 4.8 引用程序集及 WebView2 的构建目录。Chrome 测试需 Playwright，非默认路径请指定 CHROME_PATH。第二个打包参数使用单独的绝对路径。

```sh
bash tools/windows.sh "$STAGE" "$STAGE/widget-preview.zip"
bash tests/widget-layout.sh "$STAGE"
bash tests/win-flow.sh "$STAGE"
node tests/widget.cjs "$STAGE/win/assets/ui"
node tests/windows-removal.cjs "$STAGE/win/assets/ui"
node tests/panel.cjs "$STAGE/win/assets/ui"
node tests/profiles.cjs "$STAGE/win/assets/ui"
```

## Windows 实机验收项

1. 完整解压后运行 PaperDeck.exe，验证无边框、任务栏、圆角和鼠标悬停不透明度。切换其他应用，确认小组件不会一直置顶。
2. 左键点击托盘图标两次，再隐藏并重新运行快捷方式，确认原窗口恢复且只有一个客户端进程。
3. 在缩放比例不同的显示器间移动，调整大小，切换缩略、打开设置再关闭。退出、重开、断开副显示器，确认窗口落在可见工作区。
4. 通过设置和托盘各切换一次普通窗口。检查账号筛选、稿件与刷新状态，验证在缩略和隐藏状态下后台刷新仍能完成。
