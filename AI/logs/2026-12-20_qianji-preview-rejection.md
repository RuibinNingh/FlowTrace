# 2026-12-20 钱迹导入核对结果

> **任务**
> - 标识：qianji-preview-rejection
> - 状态：已交付

## 背景

用户发来截图并说“你看看”。导入页显示「正在核对账单」，诊断同时显示服务器为 `parsed`、已读 121 行、校验问题 0、预览任务 `succeeded`。在 Windows 工作区接续检查并完成本地客户端修复。基线为 `ec02d67` 及上一轮留下的三处导入文件改动，后台界面计划和并行修改不属于本次任务。关联 [UI 进度](../plans/ux-overhaul/progress.md)。

服务端以 `parsed` 和已有 `preview_hash` 表示预览算完但整批不可入账。来源冲突、原导入记录后改或已撤销会保存在各行状态中，校验错误数可以为 0。旧客户端没有把这个结果推进到问题页。

## 行为变化

核对完成且整批不可导入时，第 2 步显示「这批账单暂时无法导入」，按原文件行号显示原因并结束轮询。离开后重新进入会读取已有结果，已在处理的预览继续等原任务。问题列表按页读取，详情读取中断时可以从该页重试。页面显示前 100 项，问题清单可复制已读取的明细。标题带无障碍标题语义。

## 影响文件

- `apps/flowtrace/lib/features/data_tools/stage_import_flow.dart` 识别终态、恢复已有预览并分页读取问题。
- `apps/flowtrace/lib/features/data_tools/stage_import_views.dart` 显示阻断原因、继续查找与重试操作。
- `apps/flowtrace/lib/features/data_tools/import_error_labels.dart` 提供来源冲突、后改或删除、撤销的固定文案。
- `apps/flowtrace/test/data_tools/stage_import_panel_flow_test.dart` 覆盖任务和导入状态分次读取、重开、后页冲突及明细重试。
- [数据工具模块](../modules/data-tools.md)、[导入设计规范](../plans/ux-overhaul/design-spec.md)与[进度](../plans/ux-overhaul/progress.md)已同步。核对[客户端](../modules/client.md)和[组件库](../modules/ui-kit.md)，工程入口、平台层及共享组件定义适用原说明。

## 已执行验证

- `dart format` 覆盖三个界面文件及回归测试。首次格式化发现上一轮遗留的按钮参数语法错误，修正后通过。`flutter --no-version-check test --no-pub --reporter expanded test/data_tools/stage_import_panel_flow_test.dart` 15 项通过。
- 最终运行 `flutter --no-version-check analyze --no-pub` 无问题。`flutter --no-version-check test --no-pub --reporter expanded test/data_tools test/ui test/app` 157 项通过。
- 使用 `flutter --no-version-check build web --release --no-pub --pwa-strategy=none --no-web-resources-cdn --no-wasm-dry-run --output` 在新目录构建普通 Web 入口。`seal_release.py` 封装 45 个资源。构建提示未找到 Cupertino 图标字体，产物正常生成。
- `work/qianji-preview-rejection-20261220/qa.py` 启动专用回环 PostgreSQL、API、0.5 秒轮询 worker 及普通 Web 构建。`node work/qianji-preview-rejection-20261220/browser.cjs` 首轮截图中问题页和第 122 行已经可见，浏览器无障碍树缺少标题。补齐标题语义后，以新构建和新合成账号重跑通过。
- 最终 Chrome 旅程先导入合成 121 笔，再用相同来源编号重导仅改过末行备注的文件。服务器返回 `parsed`、预览任务 `succeeded`、校验问题 0。页面显示第 122 行内容冲突，停止核对轮询，离开后重开仍显示同一问题。两批共两次预览，只有首批发送正式导入请求。核对了 1280×900 桌面和 390×844 暗色布局。回执和截图见 `outputs/validation/qianji-preview-rejection-20261220/verified/`。已关闭本次隔离数据库、API 和 Web 服务。

## 未执行验证

验收使用合成账单。截图中的真实导入记录及具体冲突原因未查验。交付范围为本地源码和 Web 验证构建，未做 Windows 或 Android 安装验收，未更新已交付安装包，未提交、推送或部署。
