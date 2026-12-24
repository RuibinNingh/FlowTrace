# 2026-12-23 功能升级包 1：备注、标签、搜索

> **任务**
> - 标识：feature-upgrade-notes-search
> - 状态：进行中

## 背景

用户原话：“开始做吧，执行整个计划”。本任务是[功能升级计划](../plans/feature-upgrade/plan.md)的包 1。界面部分等用户确认[示例](../plans/feature-upgrade/prototype/index.html)，先完成不依赖界面的搜索规则与查询。基线为 `feature-upgrade` 分支的 `2a85537`。执行环境为 Windows 本机，Flutter 3.38.3，只用合成数据。

## 行为变化

- 搜索框输入多个词时，每个词都要命中，可以命中不同字段；以前整句必须连续出现。
- 能搜到自己看得到的账户名和账单类型。看不到的私人账户不匹配，也不报错。
- 全角与半角、大小写不再影响结果。
- 大账本里连续输入明显变快。
- 日期、金额、标签、分类、类型的识别规则已在两端实现。服务端只有规则，没有新接口。
- 2026-12-24 界面完成（示例当天经用户确认）：
  - 备注可以换行，列表只显示一行，详情显示全文。
  - 记账页的标签行移到备注上方；备注里输入 `#` 选标签或新建标签。
  - 搜索页把输完的词变成条件，按日分组，标出命中文字，并提示其他账本里的结果。

## 影响文件

- 界面：`apps/flowtrace/lib/ui/ft_input.dart`、`ft_rows.dart`、`ft_controls.dart`，`lib/features/entry/entry_tags.dart`、`entry_page.dart`，`lib/features/search/`，`lib/features/transactions/`；其余页面的列表改为只取备注的一行。
- `apps/flowtrace/lib/domain/search/note_text.dart`：备注整理、取一行、识别 `#文字`。
- 测试：`test/domain/note_text_test.dart`、`test/entry/entry_tags_test.dart`、`test/entry/search_words_test.dart`、`test/ui/ui_components_test.dart`、`server/tests/data_tools/test_parsers.py`。

- 新增 `contracts/search-v1.md`、`contracts/fixtures/search/cases.json`：两端共用的规则和样本。
- 新增 `apps/flowtrace/lib/domain/search/bill_search.dart`、`server/src/flowtrace_server/domain/search.py` 及各自测试。
- `apps/flowtrace/lib/data/ledger/ledger_query.dart`：接入新规则和条件，每个视图只解析一次账单。`ledger_models.dart`：`find` 按编号直接查找。
- `apps/flowtrace/test/ledger/`：补充查询测试、合成大账本和耗时测试。
- 同步 `contracts/query-batch-v1.md` 与 `AI/modules/` 的 `contracts.md`、`ledger.md`、`ledger-data.md`。

## 已执行验证

- 共享样本：Python 111 项、Dart 5 组全部通过。
- 1 万笔合成账单的单次查询。改动前（测试模式）中位数为 209–2216 毫秒，随搜索词不同。改动后测试模式为 6–29 毫秒，提前编译（与发布版相同的方式）为 4–17 毫秒，达到 50 毫秒的目标。数据变化后的第一次查询要重新整理，提前编译下为 157–188 毫秒。
- `dart compile` 在客户端工程内因构建钩子拒绝执行，改在 `work/` 的隔离目录编译后测得上述数值。
- 客户端完整测试 1109 项通过、8 项按默认跳过；完整分析无问题。
- 服务端 `tests/domain` 217 项、`tests/contracts` 21 项通过；新增 Python 文件的 ruff 检查与格式通过。

- 界面（2026-12-24）：领域、记账、搜索、组件、偏好、账务、资产、导入和同步的客户端测试 616 项，首轮 5 项失败。其中一处是真实缺陷：最后一个词还没输完就补了空格，继续输入“大于1000”会被拆成两个词，已修正。另外 3 项是测试在自动滚动时点击，改为等滚动停下。修改后 `test/entry` 与 `test/ui` 75 项全部通过，分析没有新问题。
- 备注换行经 JSON、Excel、CSV 往返不变：`test_parsers.py` 30 项通过。

## 未执行验证

- 真实浏览器走一遍“多行备注 → # 建标签 → 搜索 → 点标签”，与“连接 AI”页面一起在隔离服务上验收。
- 浏览器和手机上的搜索耗时没有测。
- 没有推送或部署。
