# PaperDeck 微信小程序

这是本机备份查看器的开发版。打开微信开发者工具，导入本目录。项目使用游客 AppID，尚未提交审核。请勿将私有 AppID 配置、密钥或真实备份提交到仓库。

在 Mac 菜单栏选择「导出跨端投稿备份」，或在其他客户端复制 JSON。选用可信渠道传递文件，或在小程序中粘贴内容。微信中传递明文文件可能使微信和接收方接触到稿件内容，测试请用虚构数据。

小程序支持按状态与署名筛选、历史去重、总览、分组、评分、日程时区、逐篇通讯作者标记、导出和清空。本地导入会按记录 ID 合并，保留既有备注和通讯作者选择。使用较旧的备份会覆盖同编号稿件的最新状态。上限为 850 KB、1000 篇。小程序不读取网站登录信息，暂未接入云服务。

从仓库根目录运行以下测试。编译脚本接受 miniprogram-ci 2.1.31 的本地编译器目录，不需要生产账号。

```sh
node clients/tests/wechat.cjs
node clients/tests/wx-build.cjs /path/to/miniprogram-ci/dist/modules/fullcompiler/trans/wcc
```

修改共享模型后，将 clients/shared/model.js 同步到 mini/model.js。节点测试会检查两份文件完全一致。
