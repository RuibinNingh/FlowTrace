# Linux 生产部署

> - 职责：FlowTrace Alpha 的 Linux 原生安装、独立运行、HTTPS 入口、备份与恢复边界。
> - 入口：`deployment/linux/README.md`、该目录的 systemd/Nginx 配置；目标机 `/root/workspace/apps/flowtrace/README.md`。
> - 不变量：业务进程使用专用非 root 身份；数据库/附件不在静态目录；密钥不入库；恢复只进入全新隔离目标；不改动其他服务。
> - 必跑测试：正式客户端发布执行 HTTPS 版本、Web 资源和原生下载一致性核对；后端升级演练迁移并检查身份及服务就绪；浏览器与外网证据分别报告。
> - 相关：[服务端](server.md)、[后台](admin.md)、[数据工具](data-tools.md)、[Web](web.md)、[正式发布流程](../../deployment/linux/README.md#正式版本发布)、[0.1.3+4 部署记录](../logs/2026-12-20_production-release-sync.md)、[首次部署记录](../logs/2026-10-24_production-deployment.md)、[当前缺口](workspace.md#当前缺口)。

## 当前部署

含账号注销的候选版恢复旧库时，要独立保管并重放最新注销清单，核对作业和最终禁用状态后再评估切换。见[恢复手册](../../deployment/linux/README.md#含账号注销的版本)。2026-12-27 起正式环境已含注销功能，`/var/lib/flowtrace` 下的两份清单要随备份另行保管，目前还没有自动做这件事。

2027-01-01 08:50:07（北京时间），三端 `0.6.0+13` 已发布至 18473。Web 发行 `clients-0.6.0-13-5ffaf725-86d30b76`，49 项资源，下载目录 `/downloads/0.6.0-13/`。后端在 08:49:41 切到 `20270101-problem-report-5ffaf72`，数据库仍为 `0026_close_grace`。问题单独存在 `/var/lib/flowtrace/diagnostics/errors/`。见[回执](../logs/2027-01-01_problem-report-release.md)。

2026-12-27 11:53:46（北京时间），三端 `0.5.0+11` 已发布至 18473。Web 发行 `clients-0.5.0-11-f986108f-3c9c5066`，49 项资源，下载目录 `/downloads/0.5.0-11/`。后端在 11:44:16 切到 `20261227-people-f986108`，数据库升到 `0026_close_grace`。见[回执](../logs/2026-12-27_people-release.md)。

2026-12-26 12:25:04（北京时间），三端 `0.4.0+10` 已发布至 18473。Web 发行 `clients-0.4.0-10-ccd7901e-3e730a4e`，49 项资源，下载目录 `/downloads/0.4.0-10/`。后端与数据库未变。见[回执](../logs/2026-12-26_ui-v3-client.md)。

2026-12-26 00:54:50（北京时间），三端 `0.3.0+9` 已发布至 18473。Web 发行 `clients-0.3.0-9-b475402f-87e4caad`，49 项资源，下载目录 `/downloads/0.3.0-9/`。后端 `20261224-ai-access-3addd04-r2` 与数据库 `0021_ai_changes` 未变。见[回执](../logs/2026-12-26_ui-v2-client.md)。

2026-12-25 12:52:10（北京时间），三端 `0.2.1+8` 已发布至 18473。Web 发行 `clients-0.2.1-8-a9f6807b-f8d62504`，47 项资源，下载目录 `/downloads/0.2.1-8/` 新增 Windows 安装程序。后端与数据库未变。见[回执](../logs/2026-12-25_update-check-after-sync.md)。

2026-12-24 22:53:21（北京时间），三端 `0.2.0+7` 已发布至 18473。Web 发行 `clients-0.2.0-7-3addd040-9fca456c`，47 项资源，下载目录 `/downloads/0.2.0-7/`。后端为 `20261224-ai-access-3addd04-r2`，数据库为 `0021_ai_changes`，Nginx 已开通 `/mcp`。备份、两次自动退回和未验证项见[本次记录](../logs/2026-12-24_feature-upgrade-release.md)。

2026-12-22 23:33:01（北京时间），三端 `0.1.5+6` 已发布至 18473。Web 发行 `clients-0.1.5-6-502a4e07-927af94f`，46 项资源。下载目录 `/downloads/0.1.5-6/`，签名清单 `/downloads/latest.json`。后端为 `20261222-qianji-reimport-2119f40`，数据库为 `0019_import_source_history`。备份、摘要和隔离账务验证见[本次记录](../logs/2026-12-22_qianji-reimport-production.md)。

2026-12-20 18:55:50（北京时间），[三端 0.1.4+5](../logs/2026-12-20_client-updates.md) 首次接入签名更新。该历史发行的下载仍位于 `/downloads/0.1.4-5/`。生产以 `delivery-manifest.json` 的 `client_source_commit`、`backend_source_commit` 和实际指针为准。

2026-12-20 17:59:38（北京时间），[管理后台](admin.md)基于 `ec02d67` 的正式安装包叠加 `07f3b1e`，独立后端发行名为 `20261220-admin-paper-07f3b1e`。保留 185 份非后台文件、依赖、实例、同步世代和数据库 `0018_import_file_name`。此次未切换 Web 和下载。后续客户端发布从生产最新清单继承 `backend_current`、`backend_source_commit`、`backend_wheel_sha256` 和后台回执。见[验证记录](../logs/2026-12-20_admin-ui-overhaul.md)、[单独更新和回退](../../deployment/linux/README.md#管理后台单独更新)。

2026-12-20 已将已验的 0.1.3+4 Web、Windows、Android 和配套后端发布到正式 18473 入口。来源 `ec02d67`，数据库迁移至 `0018_import_file_name`。正式交付按同一版本登记 Web、原生下载和所需后端，并用生产主机的 `/run/lock/flowtrace-release.lock` 串行切换。下方保留早期发行证据。见[本次部署记录](../logs/2026-12-20_production-release-sync.md)。

2026-10-27已按用户明确授权更新三端客户端0.1.2+3，来源abb4688，包含新版UI/图表与钱迹文件自动完整导入；不是复用旧原生包。Web切到`/www/wwwroot/flowtrace/releases/20261027-clients-0.1.2-3`，原生下载为`/downloads/0.1.2-3/`。231项输入前后不变，40项Web资源与两包HTTPS完整hash通过，后端1447709/API-worker PID/环境/实例身份及Nginx配置保持。切换前备份`05c4edbc-ba14-4df6-a0c0-07d4416b1150`已校验5文件/228295B，控制备份为`/root/workspace/backups/flowtrace-clients-20261027T145552Z`；旧Web/下载保留，本包没有回退、DDL或真实账本导入。APK原.dev证书/code3、Windows未签名和设备/旧库边界见[本包记录](../logs/2026-10-27_qianji-auto-import-production.md)。

2026-10-24按用户追加“生产部署啊”已更新Web为`0.1.1+2`并发布同版本Windows/APK HTTPS下载，三端内置正式地址。原生包复用`158ebc2`已验字节，新Web来源`5f3e813`；后端继续1447709，无DDL/API/worker替换或账号/账务迁移。原“仅本地交付”边界已被本次授权覆盖，构建与部署回执分见[重建记录](../logs/2026-10-24_native-client-rebuild.md)、[部署记录](../logs/2026-10-24_client-production-deployment.md)。

2026-10-24 按用户明确授权部署到 `192.168.0.145`，项目运维文档放在 `/root/workspace/apps/flowtrace/`。服务器 wiki 实际为 `/root/workspace/wiki/`；只提供背景、稳定约束和项目入口，运行配置及本手册是操作依据。

访问入口为 [FlowTrace](https://home.ruibin-ningh.top:18473/) 和[后台登录](https://home.ruibin-ningh.top:18473/admin/login)。家庭网络 80/443 不适合该入口，使用独立 TCP 18473；BT/UFW 主机规则及 OpenWrt 精确 DNAT/回流已保存。Windows 使用域名、不跳过证书验证得到 200；这是局域网经公网地址回流，未取得独立外网验收。

| 项目 | 已落地配置 |
|---|---|
| 系统与数据库 | Debian 13.5、原生 PostgreSQL 17.11；`flowtrace_prod`，专用非超级角色 `flowtrace_app`，仅本机连接 |
| Python | 3.13.5，发行目录独立 venv，35项锁定依赖按 hash 安装；36个包依赖检查通过 |
| 服务 | `flowtrace-api.service` / `flowtrace-worker.service`，用户 `flowtrace`，均已启用；API 仅 `127.0.0.1:18210` |
| 程序 | `/opt/flowtrace/releases/<发行标识>`，实际运行指针为 `/opt/flowtrace/current` |
| 静态 Web | `/www/wwwroot/flowtrace/releases/<发行标识>`，服务指针为 `/www/wwwroot/flowtrace/current` |
| 原生下载 | `/www/wwwroot/flowtrace/downloads/<版本-构建号>/`，公开 Windows/APK 和 SHA-256 清单，`/downloads/` 关闭目录列表 |
| 资料 | `/var/lib/flowtrace`，`flowtrace` 所有、0700；独立于 Web、宝塔递归权限目录和旧测试资料 |
| 私有配置 | `/etc/flowtrace/server.env`、`/root/workspace/apps/flowtrace/bootstrap-credentials.json`，均 root 所有、0600 |
| 私有诊断 | OS与数据库运行开关均开启；`/var/lib/flowtrace/diagnostics` 0700、JSONL 0600，后台受权脱敏导出 |
| 反向代理 | `/www/server/panel/vhost/nginx/flowtrace-home-18473.conf`，公共域名 TLS → 回环 API；未知静态路径404 |
| 备份调度 | `flowtrace-backup.timer`，每天上海时间03:35起、随机延迟不超过5分钟，持久 timer；不自动删除备份 |
| 证书调度 | `flowtrace-certificate.timer`，每天03:10起检查；只续已有 home DNS 订单，成功后验证并 reload Nginx |

原生 PG 集群 `start.conf=auto`，`postgresql.service` enabled；实例通过 Debian generator 启动，`postgresql@17-main` 显示 enabled-runtime。本次没有重启整台主机。

## 已取得的证据

本次一致备份`4ed86241-44d3-4c7f-b075-a56aebc7e318`校验5文件/227775B，Web指针、专用Nginx配置和旧manifest保存在`/root/workspace/backups/flowtrace-clients-20261024T140019Z`。第一次切换因umask令新公开目录变0700而HTTP读取失败，已自动回退；核对stat/站点日志后只将新Web/下载目录改0755，文件0644，并以www预读通过，再切换成功。39个Web资源及两个原生包完整HTTPS取回hash一致，私有路径404；Windows域名TLS/HEAD也通过。API/worker PID、后端指针、私有env及server-info身份前后保持，ready200；没有停止业务服务或改其他站点配置。IAB实际显示生产主页，更新点击工具回执超时与后续正常截图分别保留。

最新钱迹修复：原文件105条/3退款在独立Linux库完成逐条金额/报表/重放/撤销核对，同版Web以合成105条在独立IAB完成选择文件、完整预览/确认、同步与重开；生产仅执行合成错误解析、正常/后台登录退出和脱敏导出，没有替用户导入真实账本。最终HTTPS ready200，错误请求ID与私有导出一致，敏感哨兵/文件名/凭据不在日志；API/worker active。Python3.13私有日志分派故障已窄修并在真实TCP通过后切换最终版本。

两次受控更新均先一致备份，未加DDL，仅check既有0016。最终切换前备份`ff301d6b-6b9c-4d9e-8d54-c2f8d0fa3b69`，已校验5文件/186993B；程序/Web指针、私有env和旧manifest保存在`/root/workspace/backups/flowtrace-qianji-20261024T130322Z`。最初Alpha回退材料另在`flowtrace-qianji-20261024T125008Z`，旧发行/DB/原件保留；本次没有执行恢复或回退，也没有修改Nginx/防火墙/证书。当前安全回执在项目`updates/20261024-qianji-fcdcda0/`，本地`outputs/validation/qianji-import-fix-20261024/`。

### 首次 Alpha 部署证据（保留范围）

- 全新本库真实迁移0001–0016/check成功，未迁移旧QA库；发行 wheel、35项锁定依赖独立安装成功。
- 通过真实 HTTPS 检查拒绝未登录/错误 Origin、正常登录、Secure Cookie、78B PNG上传下载、精确 account/bill push及原正文重放；只一条-125分录、余额9875。pull脚本修正多余字段后通过，恢复检查未重复金融写入；合成账号最后禁用，正式owner私人账本未写测试账。
- 真实后台HTML表单完成CSRF登录、服务概况和退出；这不是浏览器布局验收。
- 首份一致备份 `010b2d24-66aa-41aa-be1f-aaa4d3d02536` 已校验，5文件、178872B。全新独立库 `flowtrace_test_production_restore_d0aff831ef13` 实际 `pg_restore` 通过，含原图/缩略图两文件；52表内容摘要校验、余额重算、epoch改变、旧会话撤销通过，源库身份与账务未变。
- API和worker受控重启后PID均改变，源实例/epoch、余额/唯一分录和图片hash保持；脱离SSH仍由systemd运行。不是整机掉电测试。
- home证书已精确续期，实际TLS证书有效期至2027-01-22 09:47:34 UTC；新定时器“尚余30天以上”分支实际执行成功，自动到期续签的未来调度未等待实测。

回执在目标机项目目录的 `acceptance.json`、`backup-create.json`、`restore-rehearsal.json`、`persistence.json`，以及本地忽略目录 `outputs/validation/production/`。不在版本库保存私有运行资料。

## 2026-10-24发行与验收快照

当前后端来源`144770926da48b8049fd05cee7c81c7e11c3356a`，wheel431617B，SHA256 `f8e69b8ac3300b1ca9f973d2b985cfd54ec0824c1b7651bddc306405ad5b8e77`，本次复用。Web来源`5f3e813625778623ca313e3eea4203c304be18ad`，release `271e839535a9f2c94f689cd45a3b54f8d156481e6dbb968d127569a64c29f8dd`；Windows/APK来源158ebc2，均为0.1.1+2并已公开下载。旧[M1候选](../plans/flowtrace/alpha-candidates.md)继续保留，opt-in诊断兼容规则不改。

新Web及上传/发布manifest在`outputs/releases/production/20261024-client-production-5f3e813/`，Web ZIP25835302B，SHA256 `a677510547fecd5ff2ddd1df4139c5a502ed97ef11ed43baf2efbe26bbfce1fe`；原生包仍由`20261024-clients-0.1.1+2/`复用。前两次生产发行与初始Alpha均未覆盖。升级提示/下载/完整摘要及回退见运行手册，私有控制回执在项目`updates/20261024-client-production-5f3e813/`。

初始生产浏览器取页超时的旧证据保留；本次相同新候选已在隔离同版服务完成真实IAB业务旅程，正式域名另验TLS/API/日志，不把它当作真实生产账本导入证据。用户可在正式Web选择原文件、映射资源并确认105条导入。本轮Android测试取消；Windows完整原生UI、独立外网与整机重启未验。其他已知待办集中见[工作区](workspace.md#当前缺口)，不将本包标为全量P8验收。
