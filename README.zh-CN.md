<p align="center"><img src="brand/PaperDeck.svg" width="88" alt="PaperDeck 小猫"></p>
<h1 align="center">PaperDeck 论文投稿看板</h1>
<p align="center"><a href="https://paperdeck.pilab.work/zh/">官网与交互演示</a> · <a href="https://github.com/elianafang/PaperDeck/releases">下载</a> · <a href="https://paperdeck.pilab.work/poster/?lang=zh">观看宣传片</a> · <a href="README.md">English</a></p>

<p align="center"><img src="docs/preview.png" width="500" alt="使用示例数据展示会议、期刊和作者筛选"></p>

同时跟进多篇投稿时，可以按会议和期刊查看进度，按作者身份筛选论文，再展开查看评审和状态变化。

| 平台 | 使用方式 |
| --- | --- |
| macOS 15 及以上 | 下载通用版 ZIP，解压并将 PaperDeck 拖入「应用程序」。支持 Apple 芯片和 Intel，可自由调整窗口及缩略总览。 |
| Windows 10 / 11 | 下载 x64 ZIP，完整解压后运行 PaperDeck.exe。需要 .NET Framework 4.8 和 WebView2。 |
| Android 8 及以上 | 下载 APK，按系统提示安装。需要 Android System WebView。 |
| iOS / iPadOS | [原生 App、Safari 扩展、桌面小组件](clients/ios)正在开发，待模拟器验证，尚未上架。 |
| 微信小程序 | [开发版源码](clients/wechat)支持导入本机备份、筛选和标记通讯作者，尚未上架。 |

同题投稿默认只计一篇。投稿日期齐全时优先统计最新一天的记录，同日或缺少日期时优先录用稿件。拒稿和撤稿保留在历史中。可指定当前稿件，也可把同名的不同论文分别计数。Mac 1.2.14 导出的备份会保留这些选择。

原 iOS 网页版已下架。已有用户可在原浏览器中打开[备份恢复页](https://paperdeck.pilab.work/app/)。Mac 版可通过菜单栏小猫导出跨端备份，Windows 和 Android 可在设置中导入 JSON。加密同步目前仅限[本地测试](clients/sync-lab)。

当前 Mac 测试版未经过 Apple 公证，Windows 可执行文件没有 Authenticode 签名。请核对[版本页面](https://github.com/elianafang/PaperDeck/releases)中的 SHA256SUMS。

## 第一次使用

1. 填写论文署名。多个姓名或不同拼写用逗号隔开。
2. 在支持联网同步的客户端连接 OpenReview 或 IEEE，Elsevier 使用单篇投稿追踪链接。需要人工验证时，在对应平台完成。
3. 点击刷新。可按一作、二作、通讯作者或尾作者筛选，也能通过「自定义通讯规则」逐篇标记。
4. 展开会议查看评审分数、ARR 综合评价和已收录会议的日程。默认时区为 AoE，可切换为北京时间。最终日期和决定以会议官网及投稿平台为准。

已拒稿、已撤稿的历史记录保留在列表里，不重复计入有效稿件。窄窗口隐藏期刊全称，保留稿号。

各设备独立保存数据。Mac 的 App 密码用于本机加密，遗忘后无法恢复原加密内容。备份文件可能包含尚未公开的论文信息，请妥善保管。

[源码构建与测试](docs/BUILD.md) · [安全反馈](SECURITY.md) · [MIT 许可证](LICENSE) · [品牌与图标](BRANDING.md)
