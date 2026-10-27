# 2026-10-27 钱迹文件自动完整导入与三端生产更新

> **任务**
> - 标识：qianji-auto-import-production
> - 状态：已交付

## 背景

用户提供桌面钱迹XLSX并要求“适配一下账本格式,直接导入似乎不行”；询问客户端后明确答复“都更新吧 生产”。授权本次Web/Windows/Android统一重建、生产Web与原生下载更新，包含前包已完成UI；不代表自动导入用户真实账本。无子代理。Git基线90f6f1b，开始时已有前包UI差异，保持并纳入本次用户授权交付。构建前保存本地恢复提交`abb468801ac009de26042cb2e4d3843fe956235b`，231项实际构建输入前后保持；三端统一0.1.2+3、普通main、production profile。Windows PowerShell/Flutter3.38.3，日期采用Asia/Shanghai。

## 行为变化

钱迹文件触发普通入口50条/5MiB限制时，自动切换已有完整导入并将已选原件持久保存；原件不重选、不拆分，不自动上传或正式写入。其他解析错误照常保留，持久保存失败保留原选择；同一普通/完整入口的身份、权限及预览确认保持。普通服务端50条/5MiB契约不变。

三端包含前包首页/导航/统计重设计、完整期间图表和流线F图标。Web与Windows/APK下载已生产更新；后端1447709、API-worker PID、环境摘要、实例身份及Nginx配置保持，无DDL或真实账本代写。手动地址和资料空间保持，Android仍沿用原.dev包名/Debug证书、versionCode3。

## 影响文件

`apps/flowtrace/lib/features/data_tools/data_tools_page.dart`、对应页面回归测试、`pubspec.yaml`；合成浏览器入口`tool/import_preview.dart`与`tests/e2e/qianji-auto-import/`。前包UI改动保留；生命周期窄改在异步前捕获TabController，不持有失效BuildContext。新增5目标覆盖两种超限、超5MiB、不误转其他错误、落盘失败保留来源。

根/客户端README、AGENTS授权事实、AI入口及data-tools/client/web/windows/production-deployment/workspace模块、Linux/Windows说明和现有plan/progress同步实际状态。核对contracts/server/client-sync/ledger-data/preferences：业务契约、API导出、数据库和偏好字段未改，无需空改动。旧已交付日志保留原文；前包“未提交/未部署”是当时快照。

本地产物在`outputs/releases/production/20261027-clients-0.1.2+3/`，证据在`outputs/validation/qianji-auto-import/`，私有助手在忽略的`work/qianji-auto-import-production-20261027/`。服务器控制目录`updates/20261027-clients-0.1.2-3/`，Web目录`/www/wwwroot/flowtrace/releases/20261027-clients-0.1.2-3`，公开下载`/downloads/0.1.2-3/`。

| 产物 | 字节 | SHA256 |
|---|---|---|
| Web ZIP | 27355970 | a115d9508bd8060a2d6434c404e812faf50712912792dd180acedaf7c00f97a2 |
| Windows x64 ZIP | 30603058 | 859ecc45ac30c591b4c891595c2cf890333f5d219f31fe2e0a5645ac2a1d2c9f |
| Android ARM64 Debug APK | 104528829 | a02fb85b510e06c3adf3b24944d66bdd79d4b6d1f0386d006eeba6ccc07b2b84 |

## 已执行验证

原件只读：16200字节，SHA256 `5f1725c8d15e9dd6a7c9b196d1688c6ee724bcd3844bf2911b5524f5f8affa2f`；真实声明A1/106物理行、19列、无公式。普通mapping检查在第52行返回too_many_rows；完整生产parser配隔离UUID映射解析105/105，101支出/3退款/1收入，10类映射、无账户/标签。未持久保存私人单元格或写入正式数据库。

钱迹解析26测试通过；客户端数据工具127测试通过；阶段集成排除既有未接收回款历史坏测试后1024通过/8专用live默认跳过。最后TabController生命周期窄改后14页面目标通过、3路径范围分析无问题。旧红用例（两种限制未自动转入）和一次夹具getter/导入编译失败保留，证据位于`outputs/validation/qianji-auto-import/`。

隔离浏览器最终run `81f2072b-2b18-4bd5-9f83-5d744921b451`在Chrome156.0.8078.48通过真实picker→真实Python小批解析限制→自动保存→390×844手机布局→刷新重开；仅一次本机`/preview-parse` POST，没有上传/金融请求。首轮精确文字选择器不匹配合并的ARIA按钮而超时，按实测按钮重跑通过，原失败图/ARIA保留。原件使用既有pytest合成105条/19列/A1 fixture，没有复制私人备注或金额。

正式三端构建均串行：Windows Release45.0秒、ARM64 Debug APK41.1秒、Web Release46.6秒。分别执行`flutter --no-version-check build windows --release --no-pub --target lib/main.dart`、`build apk --debug --no-pub --target lib/main.dart --target-platform android-arm64`、`build web --release --no-pub --target lib/main.dart --pwa-strategy=none --no-web-resources-cdn --output <本包Web目录>`。Web seal和逐项hash成功；40运行资源加manifest/worker共42文件，release为`87a2eaf11e270bba7d9b731161c3500e1ccc3bba41bda6c991abc83bd5508725`，主JS SHA为`3805463130c6d92582c7b50ea09e5ecad5ebc600bbd160d6195c0aa918fbe78d`。原有Cupertino字体提示保留，不扩大为所有平台字体已验。

`Package-FlowTrace.ps1` production/qa=false、新目录`Expand-FlowTrace.ps1`逐文件hash通过，FileVersion0.1.2+3、NotSigned。新解压Windows以Hidden及独立data-dir真实启动，仅读schema5、正式默认地址及0金融待传，CIM核自有PID/exe后关闭。aapt核.dev/code3/name0.1.2/arm64，apksigner v2通过；证书SHA256 `2f185c936ad71ad0908b1e885ac02543e7d0ff2451abbd6e4bf564034af7b74f`与旧包一致，没有ADB。`verify_release.py`核231输入、普通入口/默认地址、ZIP/APK CRC与已知私有值排除并生成清单。

SSH确认旧后端1447709、API/worker active、磁盘余51GiB，已读项目入口/手册/Wiki和有效下载alias。新root-only控制目录按manifest核全部上传；先执行`flowtrace-backup.service`，备份`05c4edbc-ba14-4df6-a0c0-07d4416b1150` verified、5文件/228295B，manifest SHA `b0a64aaa085548d7a34b25dec10d21917527319d7e3023926b225325ef5bd49b`。原Web指针/Nginx/旧delivery在`/root/workspace/backups/flowtrace-clients-20261027T145552Z`；新公开目录显式0755/文件0644且www预读通过，首轮原子切换成功。一次本地助手未显式UTF8读中文脚本而解码失败，后用UTF8解析重传，没有改生产配置。

正式HTTPS实取40项Web资源、两个原生包，长度/hash/MIME正确；私有路径404、ready200，API-worker PID/环境hash/指针/实例身份和Nginx保持。Windows宿主另以正常证书校验读取manifest、主JS摘要、version.json=0.1.2/build3及两个下载HEAD200；属于LAN回流，非独立外网。公开文件名使用`FlowTrace-0.1.2-3-windows-x64.zip`和`FlowTrace-0.1.2-3-android-arm64-debug.apk`，与本地+3文件原字节相同。

生产全新Chrome匿名主页和点击设置已实看，无页面异常、登录或金融写入。首轮等待语义控件超时但画面已正常；第二次根据只读壳/画布与实看坐标完成渲染检查，最终壳状态为`complete=false/onlineOnly=true`，不能据此称PWA离线/缓存完整/更新屏障已验。原回执与失败截图保留，不通过改DOM或清空资料来通过。

交付前检查Git差异、旧已交付日志原字节、相对链接、任务五节、构建输入及忽略边界；没有自动文档门禁。生产文档快照与对应Wiki实体/维护追加日志同步，保留其他Wiki修改，不执行远端Git提交。

## 未执行验证

没有自动导入真实105条，仍须用户上传、映射分类、核对全批预览并确认。后端/DB不改，未重跑完整PG/迁移/恢复；一致备份已验，没有数据库恢复或Web回退。Android设备/ADB未重新开启，APK仍为Debug/ARM64；Windows未签名，完整UI、干净机器和真实旧库升级未验。

普通生产页只验匿名主页/设置，真实登录/同步/正式导入没有重复执行；合成入口不能替代这些。最终壳回执不证明完整离线，PWA/多标签/旧版本更新仍属既有待验。原回款历史`_PauseCommit.intercept`错误和原风格info未改，整仓默认测试/分析不能称全绿；设置页“关于”仍硬编码0.1.0，真实三端元数据为0.1.2+3，已记入[非阻断待办](../modules/workspace.md#当前缺口)。

未Git推送或创建GitHub新Release，未做独立外网/IPv6、整机重启/断电或证书/防火墙/其他站点改动。旧发行、备份和失败现场保持，交付前关闭本次临时宿主/浏览器/原生进程。
