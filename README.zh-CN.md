<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

<p align="center"><a href="https://paperdeck.pilab.work/zh/"><img src="brand/PaperDeck.svg" width="96" alt="PaperDeck"></a></p>
<h1 align="center">PaperDeck</h1>
<p align="center">
  <strong>投稿进展，一眼看清。</strong><br>
  在同一个看板里查看会议评分、期刊审稿进度和作者回复截止时间。
</p>
<p align="center"><b>OpenReview</b> &nbsp; · &nbsp; <b>IEEE Research Exchange</b> &nbsp; · &nbsp; <b>Elsevier</b> &nbsp; · &nbsp; <b>Springer Nature</b></p>
<p align="center">
  <a href="https://github.com/elianafang/PaperDeck/releases/latest"><strong>下载最新版</strong></a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/zh/">在线体验</a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/poster/?lang=zh">▶ 观看 38 秒演示</a> &nbsp; · &nbsp;
  <a href="https://paperdeck.pilab.work/feedback/">反馈建议</a>
</p>

| 点按桌面，查看投稿总览 | 展开看板，按作者身份筛选 |
| :---: | :---: |
| <a href="https://paperdeck.pilab.work/poster/?lang=zh"><img src="docs/desktop-zh.gif" width="410" alt="四个工作窗口移开，露出半透明的投稿总览，随后原位恢复"></a> | <a href="https://paperdeck.pilab.work/zh/"><img src="docs/overview-zh.png" width="410" alt="示例看板按来源列出 9 篇在投和 3 篇录用论文"></a> |

<p align="center"><a href="#下载安装">下载安装</a> · <a href="#快速上手">快速上手</a> · <a href="#读懂看板">读懂看板</a> · <a href="#转投与计数">转投与计数</a> · <a href="#常见问题">常见问题</a> · <a href="#参与开发">参与开发</a></p>

**想先试试？** 打开[在线演示](https://paperdeck.pilab.work/zh/)，点击「第一作者」筛选，再展开 ACL ARR 对照各篇评分。演示使用虚构数据，无需登录。

## 下载安装

[**v1.2.20**](https://github.com/elianafang/PaperDeck/releases/tag/v1.2.20) 为 Mac 增加通知中心小组件，可自选稿件并排序。桌面表格用蓝色、玫粉色区分两种评分，稿件总数单独高亮。Windows 和 Android 同步版本号。[全部版本](https://github.com/elianafang/PaperDeck/releases)。

| 系统 | 安装包 | 安装步骤 |
| --- | --- | --- |
| macOS 15 及以上 | [通用版 ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-mac.zip) | 解压，将 PaperDeck 拖到「应用程序」并打开。支持 Apple 芯片和 Intel。 |
| Windows 10 / 11 | [x64 ZIP](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-windows-x64.zip) | 完整解压，运行 `PaperDeck.exe`。保留同目录的其他文件。需要 .NET Framework 4.8 和 WebView2。 |
| Android 8 及以上 | [APK](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/PaperDeck-1.2.20-android.apk) | 打开 APK，按系统提示安装。需要 Android System WebView。 |

> Mac 测试版尚未通过 Apple 公证，Windows 可执行文件没有 Authenticode 签名。安装前请确认来源，并对照 [SHA256SUMS](https://github.com/elianafang/PaperDeck/releases/download/v1.2.20/SHA256SUMS) 核对下载文件。可在[官网安装引导](https://paperdeck.pilab.work/zh/#install)切换系统查看步骤。

**开发中，暂未上架**

- [iPhone 与 iPad](clients/ios) · 原生 App、Safari 扩展和主屏幕小组件。已构建模拟器版，暂未上架。旧网页版用户可在原浏览器里[找回本地备份](https://paperdeck.pilab.work/app/)。
- [微信小程序](clients/wechat) · 导入备份后可预览变化、逐篇选择要合并的记录、筛选和标记通讯作者。目前只读入本地备份，无法直接登录投稿网站。

## 快速上手

1. **填写论文署名。** Mac 点击菜单栏小猫 →「首选项」。Windows 和 Android 点右上角「···」→「设置与备份」。使用论文中的实际署名，多种拼写用逗号分隔，例如 `Lin Chen, Chen Lin`。
2. **连接需要的平台。** Mac 可在首选项中勾选「钥匙串自动登录」和平台的「启动刷新」后保存，也可点 ↗ 手动登录。Windows 和 Android 打开「···」，在「自动登录与刷新」中选择平台。只跟踪期刊也可以。
3. **点击 ↻ 刷新。** 展开会议或期刊查看稿件。各来源分别显示刷新结果，判断数据新旧时请看对应平台的更新时间。

| 投稿来源 | 如何连接 | 可以查看 |
| --- | --- | --- |
| OpenReview | 使用作者账号登录 | 已支持的会议与轮次、稿件编号、评审评分和决定 |
| IEEE Research Exchange | 使用 IEEE 账号登录 | 期刊、稿号和编辑处理状态。读取时尝试将期刊、投稿状态、作者角色都切换到 All，包含合著稿件 |
| Springer Nature（试验性） | 在账号设置中连接，或打开官网完成验证后刷新 | 读取 [Your research → Submitted](https://support.springernature.com/en/support/solutions/articles/6000228447) 中可见的稿件、期刊、状态及页面提供的稿号与日期。通讯作者或投稿人可查。当前仅完成离线模拟测试。 |
| Elsevier | 从期刊邮件复制该篇论文的 **Track your submission** 完整链接。Mac 点顶部四宫格「投稿平台」图标并选择 Elsevier | 该链接对应稿件的进展。每篇稿件使用自己的链接 |

**Mac 桌面技巧**　拖动右下角调整大小，点击左上角切换半透明总览。若已在 macOS 开启「点按墙纸以显示桌面」，点一下空白桌面就能看到总览，再点一下恢复工作窗口。

**Mac 小组件**　点菜单栏小猫，选择「显示桌面小组件」或「隐藏桌面小组件」。在通知中心点「编辑小组件」，搜索 PaperDeck，直接添加「投稿总览」或「投稿明细」。总览只显示统计和更新时间，明细含论文标题、稿号、分数和状态。点按卡片可查看全部在投及录用稿件，右键可移除。点「选择稿件」可勾选并排序，中号显示前 2 篇，大号最多 5 篇。

## 读懂看板

[![展开的 ACL ARR 和 IEEE 示例，分别展示评分、历史稿件和编辑状态](docs/details-zh.png)](https://paperdeck.pilab.work/zh/)

- **会议评分**　`Average Rating` 是平均评分。ACL ARR 的 `Overall Assessment` 展示各份评审给出的总体评价。收到元评审不等于被会议录用。
- **会议日程**　会议标题下的 `Rebuttal` 和 `Notification` 分别对应作者回复期和结果通知。已收录的日程默认按 AoE（UTC−12）显示，可切换为北京时间或系统时区。官方未注明时区的日期保留原样。最终时间和决定以官网为准。
- **期刊进展**　查看稿号与 `With Editor`、`Under Review` 等状态。窄窗口里可通过稿号区分不同论文。
- **作者身份**　点击 🔴 第一作者、🟡 第二作者、🟢 通讯作者或 🟢 尾作者进行筛选。通讯作者和尾作者是独立筛选项。同一篇可以同时符合多个身份，身份数字相加可能大于总数。缺少通讯标记时，可在「自定义通讯规则」中逐篇勾选。

## 转投与计数

例如，同一篇论文先被会议拒稿，随后转投期刊。看板保留两条记录，旧稿划线，只把期刊这次投稿计入在投数量。

| 情况 | 如何统计 |
| --- | --- |
| 拒稿或撤稿 | 保留历史记录，不计入总数 |
| 多条在投或录用记录同题 | 日期齐全时取最近一天。同日或日期缺失时优先录用记录 |
| 两篇不同论文碰巧同名 | 可选择分别计数 |
| 标题改动较大 | 可能无法识别为同一篇，请核对原始记录 |

**如何纠正？** Mac 右键点击相关稿件，选择「只统计这次投稿」「同名但不同论文，分开统计」或「恢复自动识别」。Windows 和 Android 在设置中找到「同题投稿」。同组新增或结束一条投稿后会重新判断。

## 常见问题

<details>
<summary><strong>每次刷新都要重新登录吗？</strong></summary>

在「首选项」里点「查看或修改账号」，点星号验证后勾选「钥匙串自动登录」和对应平台的「启动刷新」，再点「保存」。刷新优先复用会话。会话过期且 Mac 已解锁时，PaperDeck 会尝试自动登录。Windows 和 Android 可在「···」中设置平台账号，登录过期后会尝试自动登录。额外验证请在官网完成。

Mac 点「查看或修改账号」即可查看账号名，密码显示为星号。点眼睛查看密码，或点星号修改密码时，需要 **PaperDeck App 密码**，至少 4 个字符。账号名另存为仅当前用户可读的本机文件，登录密码仍加密保存。关闭首选项后会重新锁定。首次设置时默认勾选「钥匙串自动登录」，已有账号保留原设置。启用后，由钥匙串保护单独的自动登录密钥。更新后如无法访问密钥，请在首选项里解锁并重新保存。请妥善保管 App 密码。

</details>

<details>
<summary><strong>会议更新了，期刊还显示旧数据怎么办？</strong></summary>

先看期刊对应的提示。若平台限流，请等到提示的重试时间后再点刷新。若 Elsevier 没有更新，请核对原邮件中的完整链接是否仍能打开。官网未显示的评审或决定，PaperDeck 也无法提前获取。

</details>

<details>
<summary><strong>自动刷新投稿和自动更新软件有什么区别？</strong></summary>

Mac 默认每小时刷新投稿。App 运行中若因休眠或锁屏错过刷新，恢复后补一次。在首选项里可分别设置后台刷新和自动安装软件更新，查看账号名也无需验证。

Windows 和 Android 新安装默认每小时刷新，保留已有间隔设置，可调整为 15、30、60、120 分钟或仅手动。Android 在前台运行时刷新，回到应用时补做已到期的刷新。

三个已发布客户端在启动时及每 12 小时检查软件版本。Mac 可右键点击「检查更新」设置自动安装。Windows 和 Android 在设置里管理自动安装，Android 安装时可能需要系统确认。

</details>

<details>
<summary><strong>如何换设备？备份包含密码吗？</strong></summary>

Mac 点击菜单栏小猫 →「导出跨端投稿备份」。Windows 和 Android 在「设置与备份」中粘贴 JSON，点击「合并导入」。同编号记录可能被覆盖，合并前请先备份目标设备的数据。

Mac 导出的 JSON 不含密码和追踪链接，但含有论文标题、作者、状态和评分。请私下传递，在新设备上重新连接平台。各设备独立保存数据，[加密同步](clients/sync-lab)目前仅在本地用虚构数据测试。

</details>

## 隐私与反馈

登录请求发往对应投稿平台。Mac 用 App 密码加密本机保存的账号信息，Windows 使用 DPAPI，Android 使用 Android Keystore。投稿备份和 Elsevier 追踪链接都应视为私密信息。

- [提交功能建议](https://paperdeck.pilab.work/feedback/) · 想接入新的投稿系统？请写明系统名和希望看到的状态。表单由 Web3Forms 接收并转发。
- [报告普通问题](https://github.com/elianafang/PaperDeck/issues) · 写明系统版本、PaperDeck 版本、复现步骤和实际结果。请使用虚构示例。
- [报告安全问题](SECURITY.md) · 不要公开密码、验证码、Cookie、追踪链接、备份或未发表的论文信息。

## 参与开发

从[构建与测试指南](docs/BUILD.md)开始。只想试改官网时，在仓库根目录运行以下命令，然后访问[本地中文演示](http://127.0.0.1:8000/zh/)。

```sh
python3 -B tools/prepare-web.py
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
```

| 方向 | 入口 |
| --- | --- |
| 桌面与移动客户端 | [macOS](source) · [Windows](clients/windows) · [Android](clients/android) · [iOS](clients/ios) · [微信小程序](clients/wechat) |
| 统计、登录与测试 | [共享界面与模型](clients/shared) · [自动刷新](clients/auto) · [测试用例](clients/tests) |
| 官网与翻译 | [交互演示](site) · [语言文件](locales) |

代码和文档采用 [MIT 许可证](LICENSE)。PaperDeck 名称、小猫 Logo、应用图标及宣传素材另见[品牌说明](BRANDING.md)。第三方组件遵循各自的许可证。
