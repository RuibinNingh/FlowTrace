# 2026-11-15 钱迹导入引导与可读提示

> **任务**
> - 标识：qianji-guided-import
> - 状态：已交付（仅本地）

## 背景

用户提供桌面钱迹 XLSX，要求“目前从钱迹导入的功能太麻烦了……你看看啥原因”，随后提供生产页面截图并要求“作为用户我完全看不懂，能不能变得人性化一些”。本包处理导入流程和必要验证，不开启生产发布或真实账本导入。

开工基线 `main` / `92a2116`，相对 `origin/main` 超前 2 个提交；已有六个未提交文件：两个导入页面、对应两份测试、钱迹浏览器旅程和本地预览服务器。以实际工作区为基线继续这些相关改动，保留其他资料。Windows PowerShell / Flutter 3.38.3；日期采用 Asia/Shanghai。无子代理。

## 行为变化

支持完整导入的服务器统一使用“选择文件 → 核对分类 → 确认导入”；取消普通/大文件两套可见入口。选择文件后先保存到本人资料空间，再自动上传、解析和刷新进度；恢复页面读取当前服务器状态。普通旧服务器的小批流程和服务端 50 条限制保持。

分类和账户清单自动完整读取并核验摘要，直接展示选择框；独一无二的同名选项自动匹配，收支分类分别筛选，歧义留给用户。多页清单可以前后翻页；未提交的本机选择在重开后仍保留。当前文件和一个主要下一步按钮集中呈现；分类完成进入确认步骤后收起重复选择表单。技术细节、旧尝试、清理和显式重新授权仍可展开。正式导入/撤销仍须明确确认，权限、原子写入和去重规则保持。

相同文件摘要、格式和目标账本的可继续尝试复用本机记录，不制造重复尝试；不合并历史账务批次。只展示“已识别账单”和待核对项目，不把未对应的每条账单都在主流程写成“错误”。真实格式/金额错误仍阻止预览并可查看逐行原因。

## 影响文件

- `apps/flowtrace/lib/features/data_tools/`：导入页面和引导面板；应用目录为分类选项补充既有收支类型，不新增数据库字段。
- `apps/flowtrace/test/data_tools/`：页面、自动上传、能力限制、跨页恢复、图片守卫、显式确认、失败不误报、同名分类歧义和重复原件复用。
- `apps/flowtrace/tool/import_preview.dart`、`tests/e2e/qianji-auto-import/`：独立 WASM SQLite / 回环测试入口，调用真实解析器，stage 和任务仅在内存模拟，不连接 PG 或生产。
- `AI/modules/data-tools.md`、`AI/modules/client.md`、`AI/README.md` 和现有计划进度同步当前恢复入口。核对 server/contracts/client-sync/ledger-data/web/windows：后端 API、账务协议、数据库、更新壳和平台目录未变，无需空改动；旧已交付日志不改。

## 已执行验证

原件只读复现：16200 字节，SHA256 `5f1725c8d15e9dd6a7c9b196d1688c6ee724bcd3844bf2911b5524f5f8affa2f`，声明范围 A1:A1，19 列、105 条、10 个分型分类、无账户。`inspect_mapping_requirements` 在物理第 52 行返回 `too_many_rows`；真实 `open_stage_source` 未配分类时 105 条均为 `mapping_required`，补隔离 UUID 分类映射后 105/105 无错误，101 支出 / 3 退款 / 1 收入。原件未改，私人单元格未写入仓库或正式数据库。

`flutter --no-version-check test --no-pub test/data_tools --reporter expanded`：129 项通过（45 秒），含新增去重复用和分类歧义目标。随后恢复服务器状态、预览分页与手机布局调整，面板 11 项复验通过（9 秒，`work/humanized-panel-verified-final.log`）；清理不再使用的小批转完整导入路由后，页面 14 项复验通过（6 秒，`work/humanized-final-page-tests.log`）。最终审查修正“从首重新核对”应清空旧分页列表、同时保留选择，扩展跨页回归并再次运行两份面板测试：11 项通过（8 秒，`work/humanized-panel-review-final.log`）。这是分次定向证据，不合并为同次全套结果。

最终执行 `flutter --no-version-check analyze --no-pub lib/features/data_tools tool/import_preview.dart test/data_tools/data_tools_page_test.dart test/data_tools/stage_import_panel_test.dart test/data_tools/stage_import_panel_flow_test.dart` 无问题（9.1 秒，`work/humanized-review-final-analysis.log`）。合成入口 Web release 编译成功（68.1 秒，`work/humanized-web-build-verified.log`），目录 `work/flowtrace-dev/humanized-import-preview-20261115-final`；既有 Cupertino 字体警告保留。该构建后仅移除已不渲染的小批转完整导入路由、修正折叠恢复操作的旧分页清理，页面/面板测试和分析覆盖最终源码；截图中的主引导界面不受这两项收尾影响。

合成 105 条 / 3 类 / 3 退款的真实浏览器旅程已通过：早期 run `40484d57-3a5a-48f0-b927-70c469c6f014` 与最终 run `3a33cfe2-a1eb-4114-bff5-c5f7606ff555`，一次 picker → 自动上传读取 → 可见分类 → 选择 → 预览 → 390×844 手机布局 → 最后确认取消 → 重开；最终再核对暗色主题。真实 Python parser，模拟 stage/job，不写正式账本。请求仅 create/chunk/seal/mapping/preview，没有 apply，浏览器脚本错误为空。桌面、手机及暗色截图已人工查看，手机确认按钮可在账单列表上方直接看到。证据在忽略的 `outputs/validation/humanized-import-20261115/`，最终回执为 `browser-receipt.json`，交付示例为 `guide-preview-mobile-dark.png`。

最终 `git diff --check` 通过，六份涉及文档的本地链接目标存在；`outputs/`、`work/`证据保持忽略，Git 中没有 XLSX 原件。仅本次回环预览的两个已核对 Python 进程已停止，127.0.0.1:18208 无监听，浏览器脚本自行关闭其独立 context/browser。

失败与修正保留：初轮页面测试仍定位旧按钮；后续发现本机未提交分类选择重开被覆盖，修正 `_draftFor` 优先复用同版本草稿并由跨页测试验证。自动轮询使旧 `pumpAndSettle` 等待不结束，改用有限帧验证并销毁测试页面。首次编译合成上传参数类型不匹配已修正；第二次 Windows 相对输出目录导致 shader 写入失败，改用新绝对路径，v2/v3 本地 Web 编译成功。浏览器最初精确文字不匹配合并语义、菜单角色和重排点击时序失败，按实际 ARIA 使用按钮/menuitem 并等待短动画；即时返回 parsed 后继续动作缺失已修正并复验。各次 JSON 回执保留，未伪称全尝试通过。

## 未执行验证

未重建发布 Windows/APK，未开启 Android 设备测试，未向生产上传或导入原文件。浏览器使用真实共享 Flutter 页面和解析器，但不能替代真实账号/PG/worker/同步的端到端导入验收；本包没有新后端行为，不重跑完整 PG/迁移/恢复。未验证 20 万不同资源容量，既有性能边界保持。

尚未提交、推送或部署，本地修改不代表线上已更新。额度接口不可用，当前额度未知。
