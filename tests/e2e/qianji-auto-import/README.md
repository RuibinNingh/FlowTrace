# 钱迹普通入口自动转完整导入验收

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
