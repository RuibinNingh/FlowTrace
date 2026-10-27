# 首页与统计重设计浏览器验收

此入口只验证真实Flutter生产页面和本地账务/报表投影的视觉与导航。`tool/ui_preview.dart`不接API，不打开普通`flowtrace`库；必须给`run`参数，库名为`flowtrace-ui-preview-<run>`。页面中的“合成演示”和9条样本不代表用户真实账务。Chrome使用全新临时context，不使用用户浏览器资料。

从仓库根目录构建与封装新的隔离目录：

```powershell
Set-Location apps/flowtrace
flutter build web --release --no-pub --target tool/ui_preview.dart --output ../../work/flowtrace-dev/ui-redesign-preview-final
Set-Location ../..
python apps/flowtrace/tool/web_release/seal_release.py work/flowtrace-dev/ui-redesign-preview-final
python tests/e2e/ui-redesign/serve_preview.py --build ui-redesign-preview-final
```

已封装目录不可重复覆盖，重新构建应使用新的预览目录或在已停止服务后明确处理自己的旧候选。服务器只绑定`127.0.0.1:18207`，发送COOP/COEP和no-store。普通交付始终从`lib/main.dart`构建，不能发布合成入口。

在另一个终端设置现有Playwright依赖后执行：

```powershell
$env:NODE_PATH = 'C:/Users/ruibi/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules'
node tests/e2e/ui-redesign/journey.cjs
node tests/e2e/ui-redesign/journey.cjs dark
```

脚本通过真实语义控件操作：1440×960首页/统计→收入/支出筛选→年度12个月→折线→844×390全屏→390×844统计/预算/日历→手机首页/展开分析→刷新重开。深色模式另验桌面首页。所有非回环请求被拒绝并记入回执；本次最终两种模式均无非回环请求和运行异常。脚本关闭自己创建的context/browser；静态宿主在验收完成后按已确认进程身份停止。

截图、ARIA树和按run保存的回执位于忽略目录`outputs/validation/ui-redesign/`。原字体回退/语义选择器失败及重跑回执保留。回执证明合成页面交互，不替代普通入口登录/同步、原生Android/Windows、完整离线更新或生产验收。任务证据见[维护记录](../../../AI/logs/2026-10-27_ui-redesign-chart-fix.md)。
