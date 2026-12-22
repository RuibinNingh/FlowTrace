# 2026-12-20 钱迹撤销后重导与 Windows x64 本地交付

> **任务**
> - 标识：qianji-reimport-after-undo
> - 状态：已交付

## 背景

钱迹账单整批撤销后再次导入会被拒绝。用户要求“不再因为此原因拒绝”，并要求“打包给我Windows版本”。本地 Windows 包从 `debf6e33ce799e1fb2074f72c2f33c75bcf4a84f` 导出，叠加工作区的三份钱迹客户端文件及定向回归。接续[钱迹核对结果修复](2026-12-20_qianji-preview-rejection.md)和[UI 重构与钱迹导入进度](../plans/ux-overhaul/progress.md)。

## 行为变化

原批次整批撤销后，同一份钱迹文件可发起新导入。新批次为重新入账的行生成新目标 ID，退款等批内关联指向对应的新目标，原批次继续保留撤销记录。仍在生效批次中的来源继续去重。发布前核对目标 ID 和新增、重复状态。升级前留下的拒绝预览可以放弃后重新选文件。

## 影响文件

- 服务端 `imports/` 和迁移 `0019_import_source_history` 保存多批来源历史，加上导入事务、钱迹完整样本和暂存发布回归。
- Flutter `features/data_tools/` 处理核对终态和重新选择文件，`test/data_tools/stage_import_panel_flow_test.dart` 覆盖客户端入口。
- 已核对[数据工具](../modules/data-tools.md)、[服务端](../modules/server.md)、[契约模块](../modules/contracts.md)、[暂存导入契约](../../contracts/import-stages-v1.md)及[钱迹导出契约](../../contracts/qianji-export-v1.md)。OpenAPI 定义、客户端平台入口和 Windows 数据目录沿用现有说明。
- 本地 ZIP 和校验文件位于 `outputs/releases/FlowTrace-0.1.4+5-qianji-reimport-local-20261220/`。ZIP 为 30,573,565 字节，SHA-256 为 `72f05d00e6e244b7e2b8ec4f1441187bee602c5910a7798f3665e332617a3975`。它与发布同事负责的同版本生产冻结包分别保存。

## 已执行验证

- Flutter 的 `stage_import_panel_flow_test.dart` 16 项和 `test/data_tools` 143 项通过。`flutter analyze` 无问题。
- 服务端直跑首次因未设置 `FLOWTRACE_TEST_DATABASE_URL` 跳过 21 项。通过 `work/reimport-acceptance-33661e/run_pg.py` 在隔离回环 PostgreSQL 启用 `0019`，重新运行 `test_import_transactions.py`、`test_qianji_export_integration.py`、`test_staging_publish.py`。21 项通过，耗时 48.10 秒，含一条现有的 TestClient 弃用提示。
- 隔离 Windows 构建先后遇到复制旧 Flutter 插件链接和 MSBuild 路径长度限制。改用 Git 快照和短路径 `C:/ft045-f9a550`，`flutter --no-version-check pub get --enforce-lockfile` 后锁文件摘要一致。`flutter --no-version-check build windows --release --no-pub --target lib/main.dart` 在 101.3 秒内成功。来源及叠加摘要见构建目录的 `build-source.json`。
- `Package-FlowTrace.ps1` 使用 `production` 配置包装普通入口。`Expand-FlowTrace.ps1` 校验 ZIP 与清单中 32 个文件，解压后的 `app.so` 与编译产物摘要一致，ZIP CRC 检查通过。EXE 文件版本为 `0.1.4+5`，Authenticode 状态为 `NotSigned`，微软 VC 运行库签名有效。
- 首轮 SQLite 探针的命令行转义和待同步表名有误。以脚本读取 `pending_operations` 后，从解压目录用全新 `--flowtrace-data-dir` 启动通过。SQLite `quick_check` 为 `ok`，schema 为 5，待同步操作为 0。验证进程已关闭。
- 用相同客户端快照构建并封装 46 个 Web 资源。在独立 PostgreSQL、API、worker 和真实 Chrome 中导入合成 121 笔，撤销后从同一文件导入至不同批次，再尝试修改末行的版本。仍生效的来源在第 122 行显示冲突并停止轮询，重开和暗色窄屏状态通过。共发出 3 次预览、2 次导入、1 次撤销，页面无运行错误。见 `outputs/validation/qianji-reimport-f9a550/verified/receipt.json`。

## 未执行验证

Windows 验证使用新本地资料目录，未执行现有 Windows 资料的覆盖升级，也未使用真实账本。0019 仅在隔离环境验证。本轮 Windows 包供本地交付，未提交、未推送或部署。已通过 Paseo 确认由客户端发布同事在静态包验收后持共用锁发布其基于 0018 的冻结版本。
