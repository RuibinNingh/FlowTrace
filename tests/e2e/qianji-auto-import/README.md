> 2026-12-20起导入界面已重做，当前验收脚本为 [`tests/e2e/ux-overhaul/import_journey.cjs`](../ux-overhaul/import_journey.cjs)（同一 `serve_guided_preview.py` 宿主与 `tool/import_preview.dart` 构建）。本目录的旧 journey 脚本按旧界面文案编写，仅作历史参考。

# 钱迹导入引导验收

## 2026-11-15 当前流程

支持stage时，`DataToolsPage`直接进入共享`StageImportPanel`：选择文件后自动上传/读取，分类直接展示并保持草稿，预览后仍需最后确认。`tool/import_preview.dart`是合成入口，使用独立run命名的WASM SQLite，不访问普通数据库；生产入口仍为`lib/main.dart`。

`serve_guided_preview.py`只监听127.0.0.1:18208，调用真实`open_stage_source`解析器；stage、job和预览状态仅在内存模拟，不连接PG、不登录生产、不产生正式账务或真实同步。`serve_preview.py`仍提供旧小批解析器辅助；下方旧journey脚本只对应历史界面，不用于当前验收。

```powershell
# 仓库根目录；用新的绝对输出路径，避免Windows shader工具的相对路径问题。
& server/.venv/Scripts/python.exe tests/e2e/qianji-auto-import/create_guided_fixture.py
Set-Location apps/flowtrace
flutter --no-version-check build web --release --no-pub --target tool/import_preview.dart --pwa-strategy=none --no-web-resources-cdn --no-wasm-dry-run --output C:/Ruibin_Ningh/program/FlowTrace/work/flowtrace-dev/humanized-import-preview-20261115-final
Set-Location ../..
$env:FLOWTRACE_QIANJI_PREVIEW_DIR='C:/Ruibin_Ningh/program/FlowTrace/work/flowtrace-dev/humanized-import-preview-20261115-final'
& server/.venv/Scripts/python.exe tests/e2e/qianji-auto-import/serve_guided_preview.py
# 在另一终端使用可用的Node和Playwright依赖运行：
node tests/e2e/qianji-auto-import/guided_journey.cjs
```

新旅程验证一次真实picker、自动上传读取、3类选择、105条预览、390×844布局、确认对话框取消、刷新重开和暗色主题；确认前不允许apply请求。合成文件含101支出/3退款/1收入，不复制私人单元格。回执、ARIA及截图在忽略的`outputs/validation/humanized-import-20261115/`，最后执行结果见[任务记录](../../../AI/logs/2026-11-15_qianji-guided-import.md)。这不代替普通账号、真实PG/worker与原生设备验收；容量上限也未由此证明。

## 2026-10-27 历史验收

生产入口仍为`lib/main.dart`。`tool/import_preview.dart`仅验证真实DataToolsPage、StageImportStore与WASM SQLite；必须提供独立run，数据库名为`flowtrace-import-preview-<run>`，不访问普通flowtrace库。测试身份/目录为合成；回环服务的`/preview-parse`调用真实Python小批mapping解析器，不连接PG，也不提供上传、apply或undo。

## 执行

使用新输出目录构建合成入口并封装，启动只监听127.0.0.1:18208的服务：

```powershell
Set-Location apps/flowtrace
flutter build web --release --no-pub --target tool/import_preview.dart --pwa-strategy=none --no-web-resources-cdn --output ../../work/flowtrace-dev/qianji-auto-import-preview
Set-Location ../..
python apps/flowtrace/tool/web_release/seal_release.py work/flowtrace-dev/qianji-auto-import-preview
& server/.venv/Scripts/python.exe tests/e2e/qianji-auto-import/serve_preview.py
```

原封装目录保留，重新运行构建需新的干净输出；不覆盖生产或旧证据。合成XLSX由既有Python测试的`content`/`record`生成，105条/19列，声明范围A1，原件为`outputs/validation/qianji-auto-import/QianJi_synthetic_105.xlsx`。不从用户私人账本复制备注或金额。

```powershell
$env:NODE_PATH = 'C:/Users/ruibi/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'
node tests/e2e/qianji-auto-import/journey.cjs
```

脚本使用全新Chrome context和真实文件选择器，只选一次文件，经过真实小批解析的too_many_rows回执后，验证自动切入完整导入、本机原件持久保存、390×844手机布局和真实刷新重开。唯一POST为本机`/preview-parse`，没有上传或正式金融请求。原件摘要和每个run回执、截图/ARIA写入忽略的`outputs/validation/qianji-auto-import/`。最终run `81f2072b-2b18-4bd5-9f83-5d744921b451`通过；首轮精准文字选择器不匹配合并语义的失败保留，按真实按钮定位重跑，不修改应用DOM或注入身份。

此项不替代普通入口的真实账号登录/同步/正式导入、原生设备和多标签升级验收。本次生产更新/实际用户文件只读校验见[任务记录](../../../AI/logs/2026-10-27_qianji-auto-import-production.md)。
