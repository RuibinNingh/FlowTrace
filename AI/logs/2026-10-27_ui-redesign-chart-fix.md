# 2026-10-27 首页与统计重设计、柱图及日期显示修复

> **任务**
> - 标识：ui-redesign-chart-fix
> - 状态：已交付

## 背景

用户原话：“目前UI分布很不合理也很难用 重设计一下,还有图表显示有问题,正常打开看不到柱状图长日期”。基线为本地`main`/`origin/main`的`90f6f1b5b5336cdee8772691001b849d38be7480`，开始时`git status --short --branch`干净。执行环境为Windows PowerShell、Flutter 3.38.3/Dart 3.10.1，任务日期按Asia/Shanghai。

本包限定为现有首页、导航、统计的布局与图表可读性，延续既有业务投影、权限、草稿和资料隔离。用户授权本地实现与验证，不把旧发布/生产包授权扩展为这次生产更新。长期功能保持延期，恢复入口为[进度](../plans/flowtrace/progress.md)。无子代理。

设计采用重设计模式，保留“流线F”、中文文案、原路由与业务不变量。目标是近距离手机/桌面记账：界面安静、信息密度适中、以流水与收支为重点；变化/动效/密度/资产依赖/品牌保留五项取4/2/7/2/8。蓝色主色、蓝灰背景、明暗主题卡片、12/18px圆角、8px间距节奏，动效只用原Material交互反馈。品牌源为`assets/branding/flowtrace-icon.png`，沿用Roboto/NotoSansCJKSC本地字体。常规设计选择按仓库用户指令自行完成，未另设风格审批。

## 行为变化

- 桌面使用240px分组侧栏和分别滚动的流水/概览栏；概览中先收支，再趋势和预算。手机使用流水/统计/日历/预算底部导航，搜索与设置保留在页头，草稿仍可从抽屉进入；右下角按钮显示“记一笔”。月份选择移到流水标题旁。
- 手机首页优先呈现概览与流水，趋势/预算放入可展开“本期分析”，原卡片开关、配色、千分位和金额隐私继续生效。普通金额并排，超长金额/大字号仍纵排。
- 原图表每天固定56px，初始只显示月初，月底有数据却落在视口外；自然年仍有365/366列。新共用图表适配完整可见宽度，62天以内逐日，最长36个月逐月，更长按年/多年形成最多24组，保留首尾日期刻度。
- 默认观察支出，可切换收入/支出或同时显示，避免工资等大额收入压扁日常支出；同时显示时共用同一刻度。常驻详情显示所选完整日期范围与精确金额，支持点选、悬停和左右键。所有金额累加为BigInt，只有有界绘图比例转double，极小非零柱仍可见。
- 统计概览突出支出/收入/结余，次要指标展开；完整日期范围与上一期/下一期保持同组，宽屏趋势与分类并列，窄屏顺序显示，金额单行缩放。全屏图在短屏可纵向滚动。
- 全局统一明暗卡片和边界，页头补本地中文字体回退。隐私开启时卸载图形、常驻金额详情及tooltip。没有改变账务计算、业务日期、服务端、API、同步或数据结构。

## 影响文件

- `apps/flowtrace/lib/app/app_theme.dart`：明暗配色、卡片、侧栏选中态、页头本地字体回退及记账按钮。
- `apps/flowtrace/lib/features/home/home_page.dart`、`home_report_summary.dart`：导航、月份选择、常用入口、独立滚动与手机分析展开区。
- `apps/flowtrace/lib/features/statistics/report_daily_chart.dart`：独立共用图表、精确分组、完整视口及日期金额详情；`statistics_page.dart`保留导出以兼容原调用。
- `statistics_page.dart`、`report_widgets.dart`：概览、完整日期组、趋势/分类适配、金额单行与全屏滚动。
- `apps/flowtrace/pubspec.yaml`：将已有图标接入Flutter侧栏资源，未更改图标原字节或平台图标。
- `apps/flowtrace/test/entry/report_chart_test.dart`：首次打开月底数据、年度12月/大额精确累加、跨世纪边界/分组上限和隐私/空态；原`statistics_page_test.dart`同步更多指标展开及常驻详情/tooltip同时存在的断言。
- `apps/flowtrace/tool/ui_preview.dart`、`tests/e2e/ui-redesign/`：独立合成SQLite库、回环静态宿主及真实Chrome交互。普通发布入口仍为`lib/main.dart`。
- 按改动映射同步client、entry、reporting模块；偏好消费变化同步preferences，已知验收边界登记workspace，`AI/README.md`增加恢复入口，现有plan/progress登记本包。核对UI映射、client-sync、ledger-data、Web和Windows模块：业务路由、持久化及平台层均未改，无需空改动。未追溯改写旧任务记录。

本地普通Web候选：`outputs/releases/ui-redesign-20261027/flowtrace-web-ui-20261027.zip`，27355281字节，SHA-256 `8603f8594d048e8503fef1cbc4f8b7c4cc54a6fe80057cb1cffecd6de8d31c2e`。入口`lib/main.dart`，版本保持0.1.1+2；40项运行资源的release为`913fb52650e9bcc656b3e3d51ef87004b18b19bd7c19a7b00926bd8982a0078f`，主JS SHA-256 `84634ea8488b4665e8dc1a992e11f7d7896d58422b7ac01a648c13c8cfab561c`。来源为上述提交加本次未提交工作区差异，369项输入构建前后摘要一致；元数据在同目录`candidate.json`。隔离UI预览是另一个入口和产物，不可作为普通客户端发布。

## 已执行验证

所有详细输出在忽略目录`outputs/validation/ui-redesign/`，运行数据、截图和构建不纳入Git。

1. 初始`flutter test --no-pub test/entry/report_chart_test.dart`在旧实现失败：10月27日数据中心不在390宽图表首屏范围，验证报告可用且金额12345minor；新实现同用例通过。
2. 首页/统计/快捷记账首组19目标通过；第一次仍保留旧隐私测试“金额只出现一次”的假设而失败，新常驻详情与打开tooltip同时显示，更新为两处并继续断言隐私后全部消失，重跑通过。图表/预算/纯报表规则另24目标通过，集合有交叠，不相加充作整仓测试数。
3. 阶段集成：`$taskFiles = @(rg --files test -g '*_test.dart' | Where-Object { $_ -notmatch '^test[\/]receipts[\/]receipt_history_repository_test\.dart$' }); flutter test --no-pub --reporter expanded @taskFiles`，1019通过、8专用live默认跳过，约63秒。显式排除的既有坏测试见下节。后续仅对实看发现的金额换行、图表工具条及手机页头调整，执行`flutter test --no-pub test/entry/report_chart_test.dart test/entry/statistics_page_test.dart test/entry/home_page_test.dart test/entry/home_quick_entry_test.dart test/entry/budget_preferences_test.dart test/widget_test.dart --reporter expanded`，最终25通过，约15秒。
4. 最终完整`flutter analyze --no-pub`返回1，仅原有回款历史`intercept`编译错误和风格info；修改范围`flutter analyze --no-pub lib/app/app_theme.dart lib/features/home lib/features/statistics test/entry/report_chart_test.dart test/entry/statistics_page_test.dart tool/ui_preview.dart`无问题，4.8秒。日志为`full-analyze-final.log`及`scoped-analyze-final.log`，不声称整仓分析通过。
5. 隔离预览三次构建记录保留，最终`flutter build web --release --no-pub --target tool/ui_preview.dart --output ../../work/flowtrace-dev/ui-redesign-preview-final`成功，61.5秒。普通候选`flutter build web --release --no-pub --target lib/main.dart --output ../../outputs/releases/ui-redesign-20261027/web`成功，60.1秒。两者分别运行`python apps/flowtrace/tool/web_release/seal_release.py <对应目录>`；普通40项资源逐项实取本地文件核对hash后生成ZIP。构建有非致命Cupertino字体提示，不能据此称所有平台字体问题均已验。
6. `python tests/e2e/ui-redesign/serve_preview.py --build ui-redesign-preview-final`仅监听127.0.0.1:18207；使用已安装Playwright和Chrome156.0.8078.48全新context运行`node tests/e2e/ui-redesign/journey.cjs`。最终run `936bda03-5051-4398-9fe7-f0f8f1ccfc12`通过12阶段：首页、统计、收入/支出筛选、年度12组断言、折线、横屏全屏、手机统计、预算、日历、手机首页、展开分析、刷新重开；1440×960、844×390、390×844均有截图和ARIA树。默认支出715.00、收入12000.00、结余11285.00来自独立合成生产投影。
7. `node tests/e2e/ui-redesign/journey.cjs dark`的run `a729529b-015a-4b80-86ae-a2667f9b8f40`通过深色桌面首页。最终两个run均无页面异常、布局异常日志及非回环请求。截图已实际查看，确认柱图、首尾日期、单行金额及明暗主题；先前缺字体与语义合并选择器超时均保留按run的失败截图/ARIA/回执，没有借修改DOM、注入登录或使用生产数据绕过。
8. `git diff --check`、Node语法/Python语法、文档相对链接和五节人工核对在交付前执行。10份Markdown的相对链接无断链，369项输入仍与构建前一致；普通主JS不含合成入口标识。任务无自动文档门禁。

## 未执行验证

- 未运行/修复既有未接收的`test/receipts/receipt_history_repository_test.dart:274`，其`_PauseCommit.intercept`不存在；`lib/data/receipts/receipt_history_repository.dart:229`原风格info保留。完整默认测试/分析不能称全绿；本包不扩展为回款功能修复。
- Chrome验收使用真实生产页面/本地库/报表的合成入口，不覆盖普通入口的真实账号登录/同步、真实旧库原地升级、跨标签离线更新或生产账务。普通入口完成构建与资源核对，未对生产写入数据。
- 未重建/安装Android APK或Windows包，未操作ADB/设备；共享Flutter改动不能代替原生平台验收。未运行服务端/PG测试，因为本包没有后端或协议改动。
- 未提交、推送、创建Release或部署生产；旧线上Web与原生下载保持原版本。任务结束关闭自有静态宿主和浏览器，不安装持久服务。结束时额度接口返回7天窗口已用56%/剩余44%，共享账号额度，不作为任务专属消耗。
