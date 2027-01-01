# 2027-01-01 问题报告：实现与发布

> **任务**
> - 标识：problem-report-release
> - 状态：进行中

## 背景

用户看过[复核与新计划](2027-01-01_problem-report-replan.md)后说：“示例可以不用做,直接改吧 / 到时候修好重新推送”。据此不做示例，直接实现，修好后提交、推送并发布新版本。基线 `70b0711`，分支 `people-upgrade`；线上为三端 `0.5.1+12`、后端 `20261227-people-f986108`、数据库 `0026_close_grace`。关联[计划](../plans/runtime-logging-replay/plan.md)。

## 行为变化

- “本机诊断”改为“问题报告”，未登录也能打开。列出最近 30 天出过的问题、错在哪一步、现在好了没有。一键导出一个文本文件，也能整份复制。
- 报告写明版本、平台、同步状态、错误码、异常类型、代码位置和之前的活动。联网且已登录时附上服务器对同一请求的记录。
- 同步、登录、附件、导入、页面渲染和未捕获的程序错误都会留下记录。超时、连不上、证书问题和中途断开分开记（Web 除外）。
- 正常活动合并成行，不再把问题挤掉；相同的问题合并计数，恢复后标明。
- 同步页在上次没完成时显示“看看原因”。
- 服务端 500 记下异常类型和位置，拒绝记下错误码，问题单独保存 30 天。后台新增“出错记录”，可按请求编号查。导出超限时舍弃最旧的，不再丢掉最新的。
- 不记账单内容、金额、备注、密码、网址和异常文字。服务端诊断新存用户编号，仅用于判断是否本人的请求，导出和页面都不显示。
- 没有数据库迁移，依赖锁不变。

## 影响文件

- 服务端：`diagnostics/`（新增 `failure.py`、`router.py`）、`api/middleware.py`、`api/errors.py`、`auth/dependencies.py`、`ai_access/endpoint.py`、`sync/writer.py`、`worker/`、`main.py`、后台路由与模板，`contracts/openapi.json`。
- 客户端：`lib/data/diagnostics/`、`lib/core/network/`、`lib/app/`、`lib/main.dart`、`lib/data/sync/sync_engine.dart`、`lib/features/` 中的问题报告、身份、同步、首页、设置和导入，Android 的 `ImageExportBridge.kt`，`pubspec.yaml`。
- 测试：两端诊断测试；`search_preferences_test.dart` 的日期断言在跨年后失效，改为按年份判断；`test_diagnostic_http.py` 改用普通请求计数，因为健康检查不再记录。
- 文档：诊断、后台、客户端、同步、服务端模块，计划与进度，索引。

## 已执行验证

- 服务端全套 1782 项通过、6 项跳过，17 组各用全新隔离库。首轮有 22 项失败：21 项是同组的前一文件留下任务所致，原代码按同样分组也失败 21 项，单独运行全部通过；1 项是满负荷时超过 0.8 秒的时限，空闲时重跑通过。
- 客户端全套 1348 项通过、9 项跳过；`flutter analyze` 没有错误或警告。
- 真实 Chrome 与隔离服务：让 `/sync/push` 抛出 `KeyError`，记一笔账。导出的文件里有步骤、500、请求编号、`KeyError` 和 `sync/writer.py:114`；搜不到备注、金额、用户名、密码、地址和异常文字。去掉故障后自动标记已恢复，后台按编号查到同一条。
- 浏览器验证中发现并修复三处：Web 引擎从不调用 `PlatformDispatcher.onError`；登录前的错误存进草稿空间，报告页看不到；开关探针忙时后台误报“没有开启”，客户端查询和导出也有同样问题。
- 原生正式包的位置可读：同一段代码提前编译后得到 `server_address.dart:19`。Android Kotlin 正式编译通过。

## 未执行验证

- Windows 保存框和 Android 文件选择没有实机操作。
