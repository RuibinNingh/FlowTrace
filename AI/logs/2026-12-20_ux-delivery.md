# 2026-12-20 客户端收尾、导入与同步联调及三端验收

> **任务**
> - 标识：ux-delivery
> - 状态：本地交付，未推送、未部署

## 背景

本地 main 从 043f899 干净工作区开始。用户要求“补齐剩余页面的 UI 重构”“修复导入预览未隐藏金额、查看导入账单跳转失效等问题”“补齐记账后撤销、删除撤销等交互”“实施后端计划，完成自动同步和导入联调”“完整回归、三端构建及实际体验验收”。见[计划](../plans/ux-overhaul/plan.md)。Windows 本机，Flutter 与隔离 PostgreSQL。上轮记录的 1044 项通过与 043f899 实际复核不符，基线为 1043 通过、8 跳过、1 文件加载失败。

## 行为变化

补充搜索、批量操作、移动、管理、应用保护和诊断的可点击示例，沿用已确认的组件。修正退款历史测试对 Drift 拦截器的调用，保留事务暂停和权限变更断言。

管理、筛选、批量维护、移动、图片导出、保护与诊断已使用共享组件。原有 3 个样式例外全部移除。导入预览及完成页遵守金额遮盖，按新增目标编号打开本地搜索。

记账、再记和详情删除提供短时撤销。撤销新增通过正常删除，撤销详情删除只取消尚未冻结的原操作。保留删除前确认，按设计规范第 5 节修正了组件手册的相反示例。日期长按打开日历。

## 影响文件

原型 app.js、计划文档、客户端 test/receipts 和 lib/data/receipts（仅补花括号）。核对退款、客户端模块，业务规则未改。

同步核对客户端、组件、管理、流水维护、诊断、偏好、数据工具及本地账务模块。改动在 apps/flowtrace/lib/features 对应目录、ui、data/ledger/ledger_query.dart 和对应测试，模块职责和 AI/README.md 路径不变。

第二批核对本地账务、客户端同步、流水维护、记账、组件手册和模块。客户端入口不变。

## 已执行验证

基线 flutter --no-version-check test --no-pub --reporter expanded。修正后 flutter --no-version-check test --no-pub test/receipts/receipt_history_repository_test.dart 17 通过。node --check 验证原型脚本。

Chrome 可点击示例的管理、搜索等九处截图见 outputs/validation/ux-delivery/demo-*.png。flutter test --no-pub test/management test/ui test/protection test/diagnostics test/preferences 46 通过，修正页签误切换，改为分段切换。test/entry 下 search_preferences、search_page、book_move_page 与 test/ui 17 通过，批量核对时去掉被弹窗盖住的持续动画。test/data_tools 134 通过，新增遮盖文本、无障碍节点与新增非重复 ID 测试，修正测试句柄释放时机。上述范围 analyze 无问题。

撤销定向 29 项通过。flutter test --no-pub test/ledger test/entry test/app test/sync 首轮 183 通过、日历补记提示 1 失败。原因是宽屏设置提示宽度时依赖主题提供浮动样式，已显式指定浮动。复测 test/entry/statistics_page_test.dart test/entry/search_preferences_test.dart test/ui test/data 205 通过，含详情删除后撤销回到原行。flutter analyze --no-pub lib test 通过。

S1 服务端通知和客户端调度已接入。按仓库映射核对客户端、同步、服务端、契约和 AI/README.md。导出 OpenAPI。flutter test --no-pub test/app test/identity test/sync test/widget_test.dart 57 通过。隔离库 pytest -q tests/test_sync_canonical.py tests/test_sync_schema.py tests/test_sync_input.py tests/sync tests/domain 370 通过，2 项并发事务失败。对分组拉取建立时明确中止的快照仅重试一次，重新鉴权且共享原时限，把全库空表假设改为核对测试账本、用户的零新增。复测 test_group_budget_retry.py 和 test_notify.py 共 5 通过。真实回环 notify_load.py 同时挂起 200 个会话，初次压测发现请求排队。合并快照并将压测客户端拆为独立连接池，四轮 8 秒等待，服务端最长 8.11 秒，客户端与服务同一进程工作集 176.84–178.29 MiB，每轮结束挂起和借出连接均为零。并发等待限制按单个 ASGI 应用实例生效。

I1/I2 按契约先行实施，新增 0017_import_stats，隔离库迁移与 tests/data_tools/test_import_stats.py、test_staging_requirements.py、test_staging_parsers.py 合计 37 项通过。客户端把零行假预览改为真实的一笔测试输入，修复分页尚未就绪时可点导入。flutter test --no-pub test/data_tools test/ui 共 144 通过，含新旧汇总隐私与超范围整数字符串，定向分析通过。服务端 OpenAPI 已导出，数据工具、服务端、契约与客户端模块已核对。

### I3、I4 分类发布与钱迹父子路径

- 扩展导入契约、分组发布与 Flutter 映射计划。冲突只返回已授权账本内同名 ID，前端刷新目录再让用户核对。发布后保留分类证明，撤销按逆序处理，保留数量供 I6 展示。
- `pg.py unit pytest -q tests/data_tools/test_stage_categories.py tests/data_tools/test_import_stats.py tests/data_tools/test_qianji_export.py tests/data_tools/test_qianji_export_integration.py` 共 35 项通过。覆盖原子预览、重放、权限、冲突、修改与后续引用、105 行退款和旧摘要兼容。服务端 Ruff 检查通过，已导出 OpenAPI。
- 首轮客户端 134 通过，两处旧撤销标题断言失效。更新断言、补发布时父子分类场景并修复三处 lint，`flutter analyze --no-pub lib/data/data_tools lib/features/data_tools test/data_tools` 无问题，`flutter test --no-pub test/data_tools test/ui` 145 通过。

### I6 跨设备导入记录

- 新增单文件名迁移 0018、按当前权限和版本筛选的合并历史及 Flutter 读取、去重和保留分类数展示。修复 AppDataToolsPage 重新包装 StageImportLease 遗漏 capabilities。旧批次核对接口保持。合成备份恢复夹具改为读取测试数据库实际版本。
- `pg.py unit pytest -q tests/data_tools/test_combined_history.py tests/data_tools/test_stage_categories.py tests/jobs/test_restore_worker.py` 19 通过，含同用户另一会话、来源路径拒绝、失权、错误版本、分页及留存证明。已重导出 OpenAPI。`flutter analyze --no-pub lib/data/data_tools lib/features/data_tools test/data_tools` 清洁，`flutter test --no-pub test/data_tools test/ui` 147 通过。

### C1 分类字标

- 同步载荷、管理编辑和本地校验支持单个可见字素。保留旧请求、旧内容摘要和显式清除语义。核对管理、同步、账务、契约、服务端、客户端、记账和导入模块。
- `pg.py unit pytest -q tests/sync/test_management.py tests/data_tools/test_stage_categories.py` 30 项通过。修正编辑器中误加的控制器后，Flutter 字标与管理测试 10 项通过。全客户端分析无问题，`flutter test --no-pub --reporter expanded` 1,078 通过，8 项需专门环境。

### 回归隔离与服务器选择

- b01353f 调整内置探针与业务路由顺序，保持探针原时限。同步暂存接口、图片来源测试期望及导出顺序。核对 server、configuration、contracts 和 jobs 模块，作业租约和处理约定无变化。
- 首轮后端单库 1454 通过、44 失败、5 错误、5 跳过。改为每套运行环境使用新库，并将备份、恢复和迁移目标分开。工作区脚本 `server/.venv/Scripts/python.exe work/ux-delivery/regress.py` 按 18 套环境互斥覆盖 server/tests 全部 135 个测试文件，最终 1508 项全部通过（groups-3.log）。`pytest -q tests/contracts` 21 项及 113 子测试通过。Ruff 检查服务端代码和测试通过。
- 根据用户补充，官方为 home，登录前和设置均可选自建，切换不转移凭据。正式 Web 首次启动时检查登录表单，改为页内选择避免弹层语义干扰。精简草稿空态、导入多分类提示。定向 Flutter 身份、偏好、根组件、导入和 UI 共 202 项通过，空态改动后再测 63 项通过，`flutter analyze --no-pub lib test` 清洁。真实 Flutter VM 两个会话失回执、冲突和墓碑检查通过（live-sync-3.log）。

### 正式入口联调与 0.1.3+4 本地交付

- 用户补充“没问题就交付吧 / Windows,APK,还有网页端”“快点 / 不需要验证太多”。沿用官方 home 与已保存自建地址，按要求缩短最终验证。
- 真实回环 PostgreSQL、API 和 0.5 秒 worker 加 Chrome 普通入口观察到 105 行合成 Excel 导入完成、精确查看 105 笔，排除另记的 57 元，含 3 笔退款。双会话实测新增和删除后的撤销通过，变更通知 123–554 ms，保存到另一端可见约 9–15 秒，早期高负载约 29 秒。导入目录和后台同步争用已修复。后一次双会话旅程通过遮盖分类页，遇到一次分组 503 及状态请求超时，未走完整条旅程。新增超时后重新查询及手动重试。对应 Flutter 分组、权限、导入等 173 通过，修正一处无效非空断言。最后 `flutter test --no-pub test/data_tools/stage_import_panel_flow_test.dart` 13 项通过，含丢回执恢复且不重复提交。联调工具见 tests/e2e/ux-overhaul/live_service.py 和 live_journey.cjs，运行证据见 outputs/validation/ux-delivery。关闭本次隔离服务、模拟器与临时数据库。
- `flutter build windows --release` 加 Package-FlowTrace.ps1，x64 未签名。Android 首版标识不符，改用构建进程环境开关 FLOWTRACE_ALPHA_UPGRADE=true 和 `flutter build apk --release`。aapt 与 apksigner 确认 .dev、code 4、ARM64 / ARMv7 / x86_64，沿用 0.1.2+3 调试证书。此前候选曾在 Android 14 模拟器启动。Web 用 `flutter build web --release --no-pub --pwa-strategy=none --no-web-resources-cdn` 和 seal_release.py，45 资源复核，构建有 Cupertino 字体提示。服务端 `python -m build --wheel --no-isolation`，检查含 0017、0018、模板和样式。未升级线上。
- 三端及配套服务在 `outputs/releases/FlowTrace-0.1.3+4/`，SHA-256 详见 SHA256SUMS.txt。Windows 为 39044573924802916597a8a92ea15645661f632591529dd760b658d14a0541b0，APK 为 fa78764e6db95742690e71226077633ba739714a2cc6a4e3d0bd7f93e081bb30，Web ZIP 为 5f978029921b3b5d682887badd9f44f975d8fb967144e2df57256897e6f95693。

## 未执行验证

本任务不含线上配置变更、生产部署、真实账本操作或推送。最后修复后没有再跑全量客户端、完整双会话旅程或原生平台升级。Windows 未做最终启动检查，Android 未做真机验收。
