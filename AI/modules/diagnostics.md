# 运行诊断与脱敏导出

> - 职责：按应用/请求隔离的受控辅助诊断、有界文件收集、多进程串行轮换/清理和独立字段投影导出。
> - 入口：`server/src/flowtrace_server/diagnostics/`、`POST /api/v1/diagnostics/lookup`、后台 `/admin/problems` 与 `/admin/diagnostics/export`；客户端 `data/diagnostics/`、`features/diagnostics/problem_report_page.dart`（“问题报告”）。
> - 不变量：诊断非业务回执；不保存令牌/正文/原图/异常文字；问题与正常活动分开存；失败不改判已提交业务；正式回执/审计仍必须同事务持久。
> - 必跑测试：标准 `python -m pytest tests/test_diagnostic_policy.py tests/test_diagnostics.py tests/test_problem_records.py tests/configuration/test_diagnostic_collection.py tests/configuration/test_diagnostic_http.py tests/test_attachments.py`；含Windows spawn时禁止无main guard的`pytest.main`包装器；页面另用独立浏览器。
> - 相关：[服务端](server.md)、[后台](admin.md)、[附件](attachments.md)、[日志设计依据](../../.agents/skills/repo-collaboration-logging/references/runtime-logging.md)。

**2026-12-20 续作** 客户端诊断页用本地时间列出事件，界面不显示请求和操作编号，复制时仍按原脱敏规则生成诊断。

## 问题报告（自 0.6.0+13 起，现行规则）

目标是出错后导出一个文件，只看它就知道错在哪一步、为什么、该改哪里。与下文旧记录不一致时以本节为准。

**服务端**

- `diagnostics/failure.py` 的 `describe(error)` 只取异常类型、起因类型、本项目内的 `文件:行号 函数`（最多 10 层）、SQLSTATE 和约束名，从不读取异常文字。读出时 `project()` 再校验一遍。
- 错误码按 `[a-z0-9_.]{1,64}` 校验，不再手抄名单。`http_request` 带上拒绝的错误码；中间件、MCP 入口、后台任务和同步写入都会记下原因。
- 问题单独存在 `diagnostics/errors/`，30 天、4 MiB，不和请求记录抢容量。成功的 `/sync/notify` 和健康检查不记。
- 每条记录带用户编号，只用来判断“是不是本人的请求”，导出和页面都不显示。
- `POST /api/v1/diagnostics/lookup`（能力 `problem-lookup-v1`）一次查 1–20 个请求编号，只返回本人的；别人的编号和不存在的编号结果相同。收集关闭时返回 `available=false`。
- 后台 `/admin/problems` 列最近 50 条，也能按请求编号查。导出超过 1 MiB 时舍弃最旧的，文件里写明。
- 收集开关的探针同一时刻只放行一个。正常记录遇忙就丢；`settled()` 会再问几次，用于写入问题、回答客户端、后台页面和导出。

**客户端**

- 存储键为 `diagnostics.v2.<空间|device>.activity|problems`。活动 300 条、96 KiB，连续相同的成功合成一行；问题 50 个、256 KiB、30 天，24 小时内相同的合并计数，断网整月合成一条。每个问题带上之前的 15 条活动。未登录时的草稿空间算作 `device`。旧的 v1 记录不再读取。
- 来源：同步（检查、拉取、上传前准备、上传、收尾）、登录和刷新会话、附件、导入解析、页面渲染和未捕获的程序错误。网络失败区分超时、连不上、证书和中途断开，Web 只能写“连不上”。
- 未捕获的错误：原生用 `PlatformDispatcher.onError`；Web 引擎保存这个回调但从不调用，所以 `main.dart` 在 Web 上用 `runZonedGuarded`。
- 报告是 `flowtrace-report-日期-时间.txt`，前半给人看，后半是同样内容的 JSON 行。联网且已登录时附上服务器对同一请求的记录。Web 走下载，Windows 走保存框，Android 走系统文件选择。
- Web 正式包的位置是 `main.dart.js:行:列`，要用同一提交重新构建才能对应源码；原生正式包直接是源码文件和行号。

## 当前记录与容量

2026-12-24 新增 `mcp_tool` 事件，记录工具名、成败和耗时，工具名只接受代码里已有的；AI 传来的参数和结果不记录。

2026-10-24生产已将OS硬开关与数据库运行开关同时开启，私有目录/文件0700/0600；实际HTTPS错误解析的请求ID与后台导出一致，敏感哨兵、文件名、密码和令牌均未进入导出。新增`import_parse_checked`记录固定格式、错误码、物理行/字段、数量、stage/request UUID；HTTP 200中的解析失败也记录，异步解析可能早于外层事务commit，不能当作金融提交回执。客户端数据工具纳入原有有界诊断环，界面显示具体安全原因和关联ID。

锁定FastAPI的惰性`_IncludedRouter`现在按注册路由递归展开，仅记录合法路由模板。Python3.13将标准Handler改为`with self.lock`，原先刻意无全局I/O锁的路由handler因此无法落私有文件；现显式实现`handle`的过滤/emit分派，保持每policy/store各自锁，避免慢探针阻塞其他应用。Windows定向30项及Linux3.13真实Uvicorn请求/私有导出通过，原轮换/容量规则不变；修复、第一次失败及生产回执见[本包记录](../logs/2026-10-24_qianji-export-import-fix.md)。下文保留原有分次测试范围。

2026-10-23新增`diagnostics/policy.py`：`build_diagnostic_policy(settings)`持每应用独立策略与惰性私有store，`bind_diagnostics(policy)`以ContextVar限定HTTP/worker/CLI作用域；无上下文时不收集私有文件。全局日志只持stderr与一个无目录的路由handler，不因第二个create_app替换第一个应用的文件目录。每个policy独立日志阈值和close，关闭一个不影响另一个；普通新thread默认无policy，AnyIO线程池复制上下文，其他线程须受信调用方显式copy_context。root已接应用/请求/worker/cleanup CLI作用域及async事件线程池；真实PG/HTTP后诊断字段已标effective，配置页面为七项已接、三项待接。

OS `diagnostics_enabled=False`为硬关闭，既不查DB也不建诊断目录。OS允许时，每次文件锁取得后的guard通过独立NullPool/autocommit固定head SELECT读取最新已提交开关；完整十键快照无效、DB不可达、读取超时、探针忙或缺配置均仅抑制私有记录。每policy最多一个非阻塞探针，忙就丢辅助记录，不排队占业务pool；探针不借业务Session、不装maintenance事务围栏、不取User/head行锁，默认只读，statement100ms/lock50ms/connect1s。连接/DNS的OS行为不宣称绝对墙钟硬截止。业务事务未提交的新值不作为已生效值。

stderr结构化运维输出继续按进程阈值运行，正式DB audit不经此开关。文件诊断是best-effort，关闭不会删除既有文件。后台导出同时核OS硬开关与当前策略，关闭/不可读时503，即使旧文件仍在。禁止在event里复用业务事务Session或等待其行锁后另连接读配置。

旧的 `flowtrace_server.diagnostics` 导入兼容，现为包。HTTP 日志包含服务端 request_id、固定事件、注册的路由模板、方法/状态/耗时；领域可显式带合法 UUID operation_id/entity_id/scope_id。事件/错误码受控、UUID 解析、数值有界、未知字段丢弃；不接受请求 URL/query、密码、token、Cookie、账单正文、图片、原始异常或任意自由文本。业务提交事件应在真实 commit 后输出，新提交与幂等重放分别处理；诊断不能反推正式提交结果。

默认 `FLOWTRACE_DIAGNOSTICS_ENABLED=true`，私有位置 `FLOWTRACE_DATA_DIRECTORY/diagnostics`。JSONL 单记录最多 2 KiB，单文件 1 MiB、3 份轮换、含当天 7 个 UTC 日期、受管合计 8 MiB；下一次写入执行清理，容量可使保留早于 7 天结束。超大记录保存合法的省略 JSON，不截断 JSON 字节。文件仅短期开句柄，线程锁和 portalocker 跨进程锁覆盖追加/轮换/清理，等待最多 2 秒。当前 portalocker 固定 4.4.1，所有参与进程必须使用同一锁约定。

只管理精确文件名、有效日期、单链接普通文件；不清理陌生文件、符号链接、junction、硬链接、配置或业务数据库。新建 POSIX 0600/0700；Windows 目录 ACL 仍由运行身份管理。未声明网络文件系统支持，Windows 多进程通过不替代 Linux 验证。

写/轮换/锁失败返回非关键失败信号，不抛回已提交业务；独立 stderr 固定提示按每进程 60 秒限流，不包含原记录/异常。不能把正式同步回执/管理审计套用这个策略：附件完成的正式审计写入失败有真实事务回滚检查。

## 导出

后台审计页提供“导出脱敏诊断”，仅当前管理会话/角色可访问。导出固定目录，没有路径参数，最多 1 MiB；每条原 JSON 再做白名单投影，拒绝/省略非法数据，超限输出明确 export_truncated。返回 JSONL、私有无缓存、nosniff、安全固定下载名，并同事务记录下载审计。不是原文件打包，也不声称把自由文本自动脱敏。原始 AI 请求/响应没有开启或保存功能。

管理员只能取得这些辅助元数据，不能通过导出读取私人账单/备份或其他文件。现有文件损坏、不可读或锁失败给安全错误，不返回原始路径。诊断关闭则导出 503；健康与业务写入不依赖诊断磁盘可写。

## 验证范围

本轮独立标准模块策略/原store24项通过（0.77秒），包含OS hard-off、严格bool/读取异常、文件锁后fresh guard、并行app/AnyIO上下文、普通thread无继承、单例handler/独立阈值/close、慢探针不持全局handler锁及单probe非阻塞限额；Windows spawn三进程目标实际执行。回执`outputs/validation/P5/admin/diagnostic-policy-ffbb7f2a-bca2-4d3e-ad80-dce1958c0e6f.xml`。

随后新d4a5隔离库标准`-m pytest`39项（12.33秒）覆盖24策略/store、3真实PG与12附件；PG真实committed false后下一条私有记录不增而正式配置audit仍在，重新true恢复；同调用方持head UPDATE及exclusive maintenance advisory时探针仍读已提交值不等行锁；schema ACCESS EXCLUSIVE时短budget failclosed且业务连接不受影响。`diagnostic-runtime-0947fad2-093d-40d6-b465-7486bfca7ee3.xml`通过。

完整配置POST/export专项5项（5.46秒）使用真实create_app且无dependency override：CSRF/当前密码提交false成功且尾部诊断不增、后续live200/export503/旧文件字节不变；提交true后live/export200恢复；第二OSfalse应用无诊断目录/export503，关闭它不影响第一应用。schema锁下live仍200。回执`diagnostic-http-33937452-bf43-4f5b-95e3-e219a5c4a0c8.xml`。root另有真实多app与async offloop两项，不能把线程池或Lambda单测代替DB/HTTP切换证据。

最终相关合并158/158（36.53秒、无skip）覆盖configuration整目录（含root两项）、策略/store/Windows spawn与附件，`outputs/validation/P5/admin/diagnostic-combined-c879116d-7d5c-422f-968d-a544bdfc73b9.xml`。唯一warning为原Starlette/httpx弃用；前一条错误测试文件路径命令无目标执行，`diagnostic-combined-a2e60c02-dd49-452a-bfa9-48d41d153a6c.xml`保留，不当通过。该回归在d4a5的0011快照执行，后续root新0012/其他模块单独核，不回填此历史范围。

首轮把spawn目标放进无main guard的programmatic pytest.main runner导致子进程重进并递归跑PG目标，另有审计断言字段错误，`diagnostic-runtime-97e51989-1f3f-4fb0-8648-968d1f48b36f.xml`失败保留。旧35f859只读核head0/true/revision0但users6，保留且不再当空库；spawn进程已自行结束，未按进程名杀。后续使用新隔离库和guarded env launcher的标准`-m pytest`子进程，不追溯改写失败或历史通过回执。

独立测试覆盖字段与再投影、轮换/保留/总量/完整 JSON、未知文件/链接保护、写失败节流、锁等待和 3 个 Windows spawn 进程的 60 条完整记录。真实 PG 测试覆盖管理员导出、未登录拒绝、令牌/密码不在包内、诊断失败仍业务成功，以及正式审计失败时原子回滚。

主代理真实浏览器下载路径已通过：合成管理员经审计页取得 2406 字节/12 行脱敏 JSONL，仅固定元数据；已退出后台。截图 `outputs/validation/P2/admin-diagnostics-export.jpg`。深层恶意输入证明来自独立测试；完整后台检索/角色筛选/保留配置与 Linux/systemd 日志管理属于 P5/P8。参考 [Portalocker](https://portalocker.readthedocs.io/en/latest/)。

## 客户端本机诊断

现行规则见本页“问题报告”一节。2026-12-20 至 2026-12-31 的旧诊断页（100 条环形记录、复制 JSONL、按尝试聚合）已由它取代。

写入失败返回 false，不向正式业务抛错，也不能用来判断账目是否提交。页面绑定资料空间，换账号先清空旧列表。
