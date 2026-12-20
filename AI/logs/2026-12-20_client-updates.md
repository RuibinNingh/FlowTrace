# 2026-12-20 主服务器发布与客户端更新

> **任务**
> - 标识：client-updates
> - 状态：已交付

## 背景

用户要求“给我的软件加一个更新功能 每次推送新版本把新版本文件上传主服务器 用户弹窗提示更新,从主服务器拉取文件然后自动更新”，随后确认“发布首版更新包及清单，同时更新生产网页”。起点为 Windows 上的 main `ec02d67`，已有其他会话的钱迹和后台变更。通过 Paseo 协调，先由其他会话发布 0.1.3+4 和后台，再用同一把生产锁发布 0.1.4+5 的静态文件，保留实际后端和数据库。关联[生产发布规则](../../deployment/linux/README.md#正式版本发布)。

## 行为变化

原生客户端从官方 HTTPS 入口匿名获取签名清单，有新版本时显示更新内容和大小。支持推迟、手动复查、下载进度和失败重试。Windows 使用独立助手核验并在父进程退出后切换程序目录，Android 交系统确认。Web 复用完整离线包、跨窗口准备及草稿写入保护。

0.1.4+5 是第一版带原生更新功能的客户端。已发出的旧版 Windows 和 Android 需要手动安装一次。此后在应用内更新，已选的自建账本服务器保持不变。正式发布走[一键发布或冻结包发布](../../deployment/updates/README.md)，普通 Git 操作不改线上。发布脚本在新目录准备、校验并保存旧版信息，通过公开 HTTPS 取回全部文件后再切换签名清单。

## 影响文件

客户端启动、设置、更新提示、原生运行器、Web 更新壳、Windows 打包、更新发布工具及测试。私钥由发布电脑的 Windows 当前用户 DPAPI 加密保存，仓库和发行包只带公钥。

更新模块、生产部署、客户端、客户端同步、偏好、Web、Windows、工作区、项目与客户端 README、AGENTS 映射、计划恢复入口、平台手册及验收说明同步。核对 UI 组件库、首页、平台验证及共享契约，未增加组件、修改账务/同步/HTTP API 契约或引入新数据表。原有钱迹错误提示和预览等待修复在冻结分支单独取样，钱迹重导 0019 和其同版本本地 ZIP 均未进入本包。其他会话保留这些文件的后续改动。

## 已执行验证

- `git status --short --branch`、`git log` 和生产入口只读核对。与钱迹、后台、整套发布三个会话确认边界，未重置其他改动。
- 首次定向分析发现一个非 const 字体引用和三处括号问题，修复后 `flutter --no-version-check analyze --no-pub lib test/updates` 无问题。`flutter --no-version-check test --no-pub --reporter expanded test/updates test/ui test/app test/widget_test.dart test/windows test/preferences test/protection test/data/update_preparation_test.dart` 66 项通过。
- 单独的旧版本演练快照只在忽略目录里把更新源指向本机并允许 Android 回环 HTTP。Windows x64 Release 与内置助手打包成功。Android 首次用 --no-pub 的 Java 注册列表仍包含 integration_test，改由 Release 构建刷新插件列表，模拟器用 x64 APK 构建成功，证书和 .dev 身份通过 aapt、apksigner 核对。演练候选不对外发布。

- 首轮 Windows 实测发现父进程退出后读取退出码失去进程句柄，`099cbb3` 先保留准确父进程的句柄。失败后重新下载使用新目录。隔离安装中加入 `personal.txt` 后拒绝替换，旧程序和额外文件保留。`python -m pytest -q tests/e2e/windows/test_update_rollback.py` 2 项通过，真实助手对合成子进程分别完成成功交接，以及启动立即非零退出后回退和重启旧程序。
- 第一次安装演练在 Android 14 独立模拟器完成首次提醒、稍后、测试备注、设置复查、拒绝权限、重试、取消安装及再次确认，覆盖后保留备注。正式生产验证再用独立 `FlowTraceUpdatesLive` 模拟器。两个模拟器均为 x86_64。
- 两个网页同时升级时曾有窗口看不到草稿。隔离 OPFS 库检查正常，四条草稿都在，但另一个窗口打开了 IndexedDB。`connection_web.dart` 用 Web Locks 串行打开 Drift。另复现 Chrome 重用刚删除的缓存锁键时报 `InvalidAccessError`，改为逐轮独立键。Flutter 无障碍标题在渲染中移动焦点可触发已分离视图异常，`web_binding.dart` 将本帧焦点处理放到帧尾。Web 测试改用真实可访问名称和保存结果，故障注入重建独立测试缓存后检查损坏字节。
- `server/.venv/Scripts/python.exe apps/flowtrace/tool/web_release/test_seal_release.py` 11 项，`node --test tests/e2e/web/worker_protocol_test.cjs` 7 项，`node tests/e2e/web/shell_acceptance.cjs --headless` 14 项通过。Chrome 回执在 `outputs/validation/P6/c20e7e7b-e304-45c1-bbfb-6e6964ab95f6`。含拒绝保存、重试、停止 worker 后阻止新窗口进入、坏包保旧版与离线处理。
- `flutter_shell_acceptance.cjs --headless --build apps/flowtrace/build/updates-0.1.3+4 --upgrade-build apps/flowtrace/build/updates-rc4` 从两份冻结包直接升级，5 项通过，回执 `ad719ab2-70c2-4d9a-9297-7235ecac44c3`。早期回执 `39ff0ba1-21d5-4441-9833-5ca0b8ff68b7` 中业务检查全部成功，升级前额外刷新旧版有两次焦点异常，旧版没有补丁。直接升级用正在运行的旧标签，离线重开验证放在新版本。不指定 `--upgrade-build` 的新版独立 5 项覆盖升级前刷新，回执 `372a072c-aba9-42fd-a802-f3da73f80c45`。两组均确认 4 条唯一备注、激活后三次并发刷新、单一存储、离线冷启，无页面异常。
- 第一轮隔离全量测试缺少 `contracts` 和 `server/tests` 的跨目录夹具，按相同冻结提交补齐后通过。最终 `refs/flowtrace/client-0.1.4-5-rc4` 为 `aeab94f58bcb57de14621d14a976afab5059a809`，只在 `work/ft-swn30g21` 从 Git 归档构建。`flutter --no-version-check analyze --no-pub` 无问题，定向 248 项通过，`flutter --no-version-check test --no-pub --reporter expanded --concurrency=5` 1099 项通过、8 项专用联测跳过。Flutter Web 构建仍有原有 CupertinoIcons 字体提示，实际页面、资源校验及图标显示通过。
- 调用 `build_clients` 冻结三端。`python deployment/updates/release.py check --folder 'outputs/releases/FlowTrace-0.1.4+5'` 检查 Ed25519 清单、三端公钥、ZIP、Web 资源与 APK 标识、三 ABI 及原有签名。`python -m pytest -q deployment/updates` 32 项通过，含文件与签名篡改、降版、路径、切换顺序、保留后台字段、回退、备份回执。Ruff 检查通过。
- 早期候选 rc2 首次上传仅写入独立私有目录，Linux 预检因 PowerShell ZIP 反斜杠分隔符停止，没有备份、切换或公开。已按原始 ZipInfo 规范化并逐项校验。正式候选再在主机临时目录演练完整 Linux 验签、真实软链切换及模拟 HTTPS 失败恢复旧指针和清单。早期候选目录已标明不可发布。
- `python deployment/updates/release.py publish --folder 'outputs/releases/FlowTrace-0.1.4+5'` 成功，上海时间 2026-12-20 18:55:50。主机 `/run/lock/flowtrace-release.lock` 持锁完成，已验证备份 `53212b72-763f-4d7b-a0d0-d9774860697b`，控制备份 `/root/workspace/backups/flowtrace-clients-0.1.4-5-aeab94f5-8e2aca81`。Web 从 `20261220-0.1.3-4-ec02d67` 切换至 `clients-0.1.4-5-aeab94f5-8e2aca81`，保留旧下载。后端保持 `20261220-admin-paper-07f3b1e`，数据库实查 `0018_import_file_name`，API/worker 主进程 2772507/2769680 保持。主机最新交付清单与本轮独立快照一致，原后台回执及后端字段原样保留。锁已释放，已向三个协作会话发回结果。
- `python deployment/updates/release.py verify --folder 'outputs/releases/FlowTrace-0.1.4+5'` 再次成功。发布机和主服务器经正式域名校验首页、worker、46 份资源、两份完整包与签名清单。`/health/ready`、`/admin/login` 和旧版摘要均为 200。`node tests/e2e/web/check_published_update.cjs 'outputs/releases/FlowTrace-0.1.4+5'` 在正式站点用临时 Chrome 验证 1280/390 宽度下的版本、手动检查“已是最新版本”、签名清单顶层导航不进离线缓存，回执 `ee681648-0a66-4cf8-ae51-8c7bb2f257fa`。
- 上线后用本次客户端源码单独降低测试包版本到 0.1.3+4，直连正式 HTTPS，未替换个人应用。Windows 仅在测试工程用驱动触发更新按钮。确认自动下载、退出换包、传入带空格的隔离数据目录重启、保留 previous，安装目录全部 33 份文件与正式 ZIP 一致，两次测试库 quick_check 均为 ok。Android 手点稍后、写入测试备注、设置检查、下载、授权并在系统里确认更新，实际安装 code 5 的 APK 摘要与正式文件一致，重开保留 FTLive0412。另核对正式版手动检查已是最新版。隔离程序、回环服务及模拟器均已关闭。证据在 `outputs/validation/client-updates/`。
- 主机 `/root/workspace/apps/flowtrace/updates/clients-0.1.4-5-aeab94f5-8e2aca81/` 留存 `production-update.json`、`production-receipt.json` 和 `client-acceptance.json`。持锁备份并补充项目 README，回读核实旧正文保持。执行 `git diff --check`、文档相对链接和忽略边界核对，仅做本地恢复提交。

| 冻结文件 | SHA-256 |
|---|---|
| Windows x64 ZIP | `f1100e2871e3c94d82e31aa11b4799d3d2f121d5f78ff7866dd9b22307b6a584` |
| Android APK | `bee639f942a1d20578849e38b7a049d6cf22e950c937b2a5f6b511ebf536eddd` |
| Web ZIP | `97b662fb33e68b5b712f3b5dd7f09d94784a4eeae6f272f4153d8e3b9ca88e01` |
| latest.json | `f8c95d49fd4b5c164e4c47720dd80c3e9142573a46ed7ac12abfbba214766d53` |

## 未执行验证

没有接触用户正在使用的应用、登录生产账号或导入真实账本。Windows 桌面锁屏，采用隔离进程和测试驱动，未做个人桌面手点或真实用户库迁移。Android 使用模拟器，未操作实体手机。没有独立外网、断电或异机恢复验证。Windows 仍未做 Authenticode 签名，Android 沿用 Alpha 调试证书。未切后端、Nginx、数据库或发布 0019，未 Git 推送或创建 GitHub Release。后续限制见[工作区缺口](../modules/workspace.md#当前缺口)。
