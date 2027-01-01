# FlowTrace Linux 生产运行手册

正式入口为 [FlowTrace](https://home.ruibin-ningh.top:18473/)，后台路径为 `/admin/login`，目标机为 `root@192.168.0.145`。2027-01-01 08:50:07 北京时间已发布 Web、Windows、Android `0.6.0+13` 和签名更新清单。后端指向 `20270101-problem-report-5ffaf72`，数据库为 `0026_close_grace`。发布记录见[本包回执](../../AI/logs/2027-01-01_problem-report-release.md)，后续查 `/root/workspace/apps/flowtrace/delivery-manifest.json` 和实际指针。

## 管理后台单独更新

2026-12-20 后台发行 `20261220-admin-paper-07f3b1e` 基于 0.1.3+4 的 `ec02d67`。独立[后台发布记录](../../AI/logs/2026-12-20_admin-ui-overhaul.md)对应生产项目目录 `updates/20261220-admin-paper-07f3b1e/`。其中 `overlay.json` 记录来源，`production-receipt.json` 记录实际后端路径、依赖、备份和资源校验，`chrome-receipt.json` 记录未登录的 HTTPS 检查。

1. 先查生产 `/opt/flowtrace/current`、`/www/wwwroot/flowtrace/current` 和最新交付清单。冻结在用后端的非后台文件及依赖，仅替换已验的 `flowtrace_server/admin/`。独立目录安装并核对发行、目录权限和依赖。代码归 root，服务仍由 flowtrace 运行。
2. 持有 `/run/lock/flowtrace-release.lock` 后复核当前链接、数据库迁移版本、实例和同步世代。取得当次已验证的备份和清单快照，原子替换后端链接，仅重启 API 与 worker。核对 HTTPS 就绪、管理登录页、静态资源、实例和数据库版本，合并最新清单中的后端字段，保留客户端字段和独立回执。
3. 本包回退只适用于后端仍指向该发行且数据库仍兼容 `0018_import_file_name` 时。在同一锁内切回 `/opt/flowtrace/releases/20261220-0.1.3-4-ec02d67`，重启两个服务，复查就绪与身份，并同步最新清单中的后端字段。不要覆盖数据库、客户端指针或后来发布的下载目录。若有后续后端或迁移，先按其对应回执判断兼容性。

## 开始试用

正式账号为 `flowtrace_owner`。初始密码在目标机 `/root/workspace/apps/flowtrace/bootstrap-credentials.json`（root:0600）；本地交接副本在忽略目录 `work/flowtrace-production/bootstrap-credentials.json`，ACL仅授予当前Windows用户。不要把该文件复制进网站、版本库或wiki。

新安装默认指向生产 HTTPS，已有手动保存的地址会保留。旧页面先保存工作、按应用内“更新”提示切换。必要时关闭其他流迹标签再重开，保留站点资料。仍指向旧地址时可按以下步骤连接。

1. 打开 Web，进入设置的服务器地址，保存 `https://home.ruibin-ningh.top:18473`。
2. 在账号页登录 `flowtrace_owner`，使用上述私有文件里的密码。
3. 进入同步页进行同步，再开始自己的记账。不要把临时试用账号 `flowtrace_test` 当作生产账号。

原生版本从 `0.1.4+5` 起可在「设置 → 关于流迹」检查更新。更早版本可手动安装当前版本。Windows 正常退出后将完整 ZIP 解压到独立可写目录，运行 `FlowTrace/flowtrace.exe`。应用未做 Authenticode 签名。Android 保留原应用覆盖安装，支持 ARM64、ARMv7 和 x86_64，沿用 `.dev` 和 Alpha 调试证书，versionCode 6。三端冻结产物在 `outputs/releases/FlowTrace-0.1.5+6/`。

[Windows x64 ZIP](https://home.ruibin-ningh.top:18473/downloads/0.1.4-5/FlowTrace-0.1.4-5-windows-x64.zip)、[Android APK](https://home.ruibin-ningh.top:18473/downloads/0.1.4-5/FlowTrace-0.1.4-5-android.apk)、[SHA-256 清单](https://home.ruibin-ningh.top:18473/downloads/0.1.4-5/SHA256SUMS.txt)、[原生更新清单](https://home.ruibin-ningh.top:18473/downloads/latest.json)。首次发布和手动复核均已通过正式 HTTPS，旧版下载路径保留。

## 正式版本发布

从 0.1.4+5 起，按[客户端发布手册](../updates/README.md)在发布电脑执行 `python deployment/updates/release.py publish --folder $folder`，`$folder` 为已验收的同版冻结目录。脚本执行下面的静态发布步骤，核对实际迁移版本和服务状态。涉及后端时先另行完成兼容升级。可用 `python deployment/updates/release.py verify --folder $folder` 复核更新清单的签名和全部正式文件。将版本下载写入原有目录或只替换 Web 会使客户端与签名清单不一致。

1. 正式客户端交付包含 18473 的 Web、同版 Windows/Android 下载和所需的兼容后端。用明确的提交和冻结产物发布，记录版本、后端需求、全部摘要和隔离验收结果。多 Agent 同时工作时，先约定切换顺序和各自负责的产物。
2. 先上传到独立目录并校验。Web 使用 `/www/wwwroot/flowtrace/releases/<发行标识>/`，原生包放入新的 `downloads/<版本-构建号>/`，同目录提供 `SHA256SUMS.txt`。核对 Web 运行资源和 Nginx 运行身份的读取权限。涉及后端时，在 Windows 上用 `git -c core.autocrlf=false archive` 导出源码再打包，避免换行被改成 CRLF。安装到全新的发行环境，以服务用户和 systemd 工作目录预检。涉及迁移时，先做一致备份并演练旧版本到新版本的升级。
3. 在生产机用 `flock` 持有 `/run/lock/flowtrace-release.lock`。持锁后重新读取 Web/后端 `current` 及交付清单，核对仍指向预期基线。后端迁移和重启就绪后再原子切换 Web 指针、公开版本下载。纯客户端发布保留清单中实际运行的后端和数据库字段。
4. 在正式域名运行 `python deployment/linux/verify_client_release.py <Web.zip> <Windows.zip> <Android.apk>`。公开文件名与本地包不同时指定 `--windows-name` 和 `--android-name`。按版本追加每项 `--require-capability`。脚本校验正式根页面、Web 版本及全部运行资源、两个下载的完整内容和清单、API 就绪及所需能力。浏览器用独立配置检查主路径。验收后更新生产交付清单，在 `updates/<发行标识>/` 保存本次回执，并向接续的 Agent 报告实际版本。

## 导入钱迹实际导出

当前Web已更新，旧页面若出现更新提示，先保存编辑内容，再按应用内提示完成更新；关掉其他流迹标签后重新打开。不要删除站点存储或清空本地数据库来“更新”，其中可能有离线账单。新页面文件格式为“钱迹 Excel（原始导出 / 公开模板）”。

1. 在“数据迁移与导出”选择目标账本和钱迹原始XLSX。超过普通入口50条等限制时会自动转入完整导入并保存同一原件；也可直接选“钱迹原始导出 / 超过50条完整导入”。普通服务端50条限制保持，不拆文件。
2. 保留原ID和关联账单列，不拆文件。按需映射账户、分类、标签或原图；收入/支出同名分类分别匹配对应类型。
3. 等待上传/解析，完成资源映射后生成整批预览；核对105条及错误数，再主动确认正式导入，最后确认已同步。
4. 出错时提供页面的行/字段、错误码、请求ID或任务ID即可；不必发送完整账单或口令。

整批撤销后可以使用原文件发起新批次。更新客户端后重新打开因旧撤销记录被拒绝的导入，核对已有对应后会重新生成预览。用户检查预览后确认入账。合成 121 行的验证见[本次回执](../../AI/logs/2026-12-22_qianji-reimport-production.md)。历史 105 行及三笔退款的金额和关联回归见[兼容记录](../../AI/logs/2026-10-24_qianji-export-import-fix.md)。

## 目录与身份

| 内容 | 目标机路径 |
|---|---|
| 运维文档与安全回执 | `/root/workspace/apps/flowtrace/` |
| 后端版本与current软链 | `/opt/flowtrace/releases/<发行标识>`、`/opt/flowtrace/current` |
| 运维脚本 | `/opt/flowtrace/operations/`，root所有；目录0755、脚本0644，无内嵌密钥 |
| 公共静态Web | `/www/wwwroot/flowtrace/releases/<发行标识>`、`/www/wwwroot/flowtrace/current` |
| 原生版本下载 | `/www/wwwroot/flowtrace/downloads/<版本-构建号>/`，专用 Nginx `/downloads/` alias |
| 数据与附件 | `/var/lib/flowtrace`，专用用户 `flowtrace` 所有、0700 |
| 数据库 | 原生PG17 `flowtrace_prod`，本机5432；角色`flowtrace_app`无superuser/createdb/createrole |
| systemd | `/etc/systemd/system/flowtrace-api.service`、`flowtrace-worker.service`、`flowtrace-backup.*`、`flowtrace-certificate.*` |
| 密钥配置 | `/etc/flowtrace/server.env`，root:0600，由systemd读取再降权运行 |
| Nginx | `/www/server/panel/vhost/nginx/flowtrace-home-18473.conf`、`/etc/flowtrace/nginx-proxy.inc` |

不要把程序放在root私有目录再放宽`/root`供www读取。私有资料不放宝塔`panel/data`，不运行递归权限“修复”。当前部署使用专用DB owner完成显式迁移与运行，未宣称另有独立迁移角色。

## 查询、启停与日志

以下命令在目标机root SSH执行；只操作FlowTrace自己的服务：

```bash
systemctl status flowtrace-api flowtrace-worker --no-pager
systemctl list-timers flowtrace-backup.timer flowtrace-certificate.timer --all
curl --noproxy '*' --fail https://home.ruibin-ningh.top:18473/health/ready
journalctl -u flowtrace-api -u flowtrace-worker -n 80 --no-pager
systemctl restart flowtrace-api.service flowtrace-worker.service
```

API的绑定是`127.0.0.1:18210`。Nginx只代理`/api/`、`/admin/`、`/health/`和`/mcp`（`/mcp`于2026-12-24启用）；`/downloads/`单独指向公开版本目录，主入口仍为固定Web文件，未知404。静态目录不含环境文件、密码和数据库。没有新增API访问日志；journal输出有服务限速，Nginx只写`/www/wwwlogs/flowtrace.error.log` warn级错误。

脱敏诊断现已开启：`FLOWTRACE_DIAGNOSTICS_ENABLED=true`且数据库运行开关为true；两者均允许才收集。私有目录`/var/lib/flowtrace/diagnostics`为0700、JSONL为0600。每条仅固定事件/路由模板/错误码、状态/耗时、行字段/数量及合法UUID；不记录原文件名、备注、正文、图片、密码或token。1MiB×3轮换、含当天7个UTC日期/合计8MiB的既有上限保持，容量可能更早淘汰记录。

后台审计页“导出脱敏诊断”走`/admin/diagnostics/export`，须当前管理员会话；导出再次白名单投影、最多1MiB且不缓存。可用页面请求ID定位`import_parse_checked`；解析成功与HTTP200均不是正式入账证明。Python3.13兼容修复已验证真实HTTP落盘/导出，诊断故障仍不改判业务提交。关闭诊断不会删除旧文件；正式DB审计不受该开关控制。

API/worker enabled；PG的`start.conf=auto`且`postgresql.service` enabled，实例由Debian generator拉起。定时器enabled、Persistent=true。进程重启与脱离终端已验证，整机重启未执行；不可把enabled当作已完成断电验收。

## 备份与隔离恢复

每天上海时间03:35起的备份走已有维护排他屏障，生成数据库custom dump、非密钥设置、附件原图/缩略图及hash清单。短暂维护窗口可能令并发请求返回忙碌；不要复制运行中的PG数据目录代替备份。

```bash
systemctl start flowtrace-backup.service
journalctl -u flowtrace-backup.service -n 12 --no-pager -o cat
```

新包位于`/var/lib/flowtrace/backups/UUID`，只有完整校验才返回`status=verified`；partial没有成功标记，应保留诊断。定时备份不自动清理旧包，需留意磁盘。首包`010b2d24-66aa-41aa-be1f-aaa4d3d02536`、5文件/178872B，已真实恢复到全新独立库`flowtrace_test_production_restore_d0aff831ef13`和`/var/lib/flowtrace-rehearsal/d0aff831ef13`；这些验收资料保留。

后续恢复必须提供全新、无表的隔离测试DB和全新附件目标，使用独立`Settings(environment="test")`及PG17的`pg_restore`，调用现有`flowtrace_server.backups.cli restore-isolated`或`restore_isolated`。不要将生产DSN传给隔离恢复，不向已有目录合并，不自动重新生成/重发旧金融请求。恢复库会更换sync epoch、撤销旧会话并冻结旧设备，源生产身份不变。生产切换需另按目标状态审阅。

### 含账号注销的版本

从 `0024_account_close` 起，服务数据目录中的 `closed-accounts.txt` 只记录已注销的用户编号。它独立于数据库和附件备份，应随每次注销更新受控副本，权限限制为服务身份可读写。恢复使用最新副本，不能用旧备份日期对应的清单覆盖它。

从 `0026_close_grace` 起，注销申请后要等 30 天。同一目录里的 `cancelled-closures.txt` 记录撤销过的申请编号，和前一份清单一起保管、一起恢复。缺了它，旧备份里已经撤销的申请会继续等待，到期后真的清理。备份之后才提交、还没到期的申请不在旧备份里，恢复后要由本人重新申请。

1. 保持恢复目标对外关闭，确认目标是独立数据库、独立目录和独立 worker。核对恢复报告和新同步代次，按目标版本执行迁移和 `python -m flowtrace_server.tools.migrate check`。从旧库升级时保存 `people_backfill` 计数。
2. 把两份最新清单复制到恢复目标的 `FLOWTRACE_DATA_DIRECTORY` 下并核对内容。若服务曾有注销记录却找不到最新清单，停止切换，先找回清单。旧备份不包含之后的注销决定。
3. 仅在指向恢复目标的环境中运行 `python -m flowtrace_server.tools.replay_closures`。该命令登记清单中重新出现或中途停止的注销，补回相关未结束的退出，并保护最后的管理身份。命令失败时保持目标离线，核实目标版本、清单和管理身份后再处理。
4. 运行目标专用 worker。检查 `account_close` 和 `book_leave` 作业，核对 `closed-accounts.txt` 中仍有用户行的账号均有 `closed_at` 且已禁用，还没到期的申请仍在等待，其他成员余额与快照正确。重跑命令应返回 `closures_queued=0`。仍在处理的账号也会跳过，单凭零新增无法证明清理完成。

密钥、PG角色、systemd、Nginx不包含在逻辑包中，须独立保管。初始root-only配置归档位于`/root/workspace/backups/flowtrace-deploy-20261024T102650Z/production-config.tar.gz`，含本次环境/账号文件及原生PG配置；证书备份同目录的`home-certificate/`。这些仍与生产同机，尚无FlowTrace异机备份/告警接入，不能把其他服务Guard绿色当作已覆盖FlowTrace。

## HTTPS、路由与续期

家庭网络使用非标准HTTPS端口18473：OpenWrt命名节`firewall.flowtrace_https_18473`只把TCP18473转发到`192.168.0.145:18473`，启用IPv4回流；主机端通过宝塔防火墙原生接口登记，UFW和live规则已核对。不要flush规则或替换全局防火墙。

路由器认证沿用服务器`/root/.ssh/config`里的`openwrt`别名和既有身份文件；只使用认证，不复制/展示私钥。规则变更前的路由器备份在`/root/flowtrace-deploy-20261024T103700Z`，主机写前备份在上述部署备份目录。IPv6公网链路没有验收。

证书位于宝塔`vhost/letsencrypt/home.ruibin-ningh.top/`，本次沿用已有DNS验证订单，精确续期至2027-01-22。原通用定时续期未覆盖此手动订单，所以新增FlowTrace专用每日检查；有效期大于30天时不触发签发，临期时只匹配该域名/保存目录的唯一DNS订单，先保存私有备份，再续期、验证域名与有效期、`nginx -t`后reload。它依赖现有宝塔DNS认证与ACME网络，不是离线承诺。

```bash
systemctl start flowtrace-certificate.service
journalctl -u flowtrace-certificate.service -n 12 --no-pager -o cat
openssl x509 -in /www/server/panel/vhost/letsencrypt/home.ruibin-ningh.top/fullchain.pem -noout -dates
```

不要改其他域名证书、重置DNS凭据或批量续期。未来自动临期调度尚未等待实测；本次真实签发及新服务“无需续期”分支分开验证。


## 升级与退出本次部署

2027-01-01 后端由 `20261227-people-f986108` 换到 `20270101-problem-report-5ffaf72`，没有迁移，两版读同一份数据结果相同。切换前备份 `dd04bced-b8a2-422a-af80-18b720bc8e65`，原交付清单在 `/root/workspace/backups/flowtrace-20270101-problem-report-5ffaf72/`。需要退回时持锁把后端链接指回旧版并重启两个服务；新客户端在旧后端上只是取不到服务器记录。

2026-12-27 数据库由 `0021_ai_changes` 升到 `0026_close_grace`。切换前备份 `d593f82b-9521-48b4-9544-0cb4beb10ca2`，原交付清单在 `/root/workspace/backups/flowtrace-20261227-people-f986108/`。用户已经能写人物、人情、头像和归属，退回旧后端会丢掉这些内容；有人在等注销时迁移也会拒绝退回。出现问题优先发布更高版本修复。脚本和回执在生产项目目录 `updates/20261227-people-f986108/`，其中 `rehearse` 用备份演练升级和退回，结束后删除副本。

2026-12-20 数据库由 `0016_backup_quarantine` 升到 `0018_import_file_name`，应用检查要求数据库版本匹配。若 Web 遇到问题，按控制备份单独回退 Web 指针并核验 HTTPS。后端无法直接换回旧版本，应评估兼容版本或在隔离目标演练恢复。控制备份位于 `/root/workspace/backups/flowtrace-20261220-0.1.3-4-ec02d67/`。保留线上新产生的账目。

2026-10-27客户端切换前一致备份`05c4edbc-ba14-4df6-a0c0-07d4416b1150`已校验5文件/228295B；私有控制备份为`/root/workspace/backups/flowtrace-clients-20261027T145552Z`，保存原Web指针、Nginx与旧交付manifest。新Web为`20261027-clients-0.1.2-3`，旧Web`20261024-client-production-5f3e813`和旧下载版本仍保留；本包未改Nginx/后端/数据库，也没有执行回退。若仅回退本次Web，先核对控制备份的`before.json`、当前新/旧指针和旧资源完整性，再原子恢复旧Web指针并核验HTTPS；不得用旧数据库覆盖新的账目。已下载的原生程序是各自版本，不随Web指针自动降级。

以下为10月24日包的回退与首次服务退出预案，原记录保留：

当前客户端生产切换前一致备份`4ed86241-44d3-4c7f-b075-a56aebc7e318`，5文件/227775B已校验；原Web指针、Nginx及manifest在`/root/workspace/backups/flowtrace-clients-20261024T140019Z`。本次仅原子切Web并添加公开下载alias，后端进程/身份/env不改。第一次因umask造成新目录0700而自动回退，之后显式0755/文件0644且以www预读通过，再成功切换；私有目录权限没有放宽。

回退本次静态发布时，仅将Web current恢复到备份的旧指针、专用Nginx文件恢复为该包写前副本，`nginx -t`通过后reload；保留下载包和新旧Web目录。不要恢复旧数据库覆盖后续账目，亦不需重启API/worker或回滚路由器。公开文件即使部署助手使用私有umask，也须在切换前显式设置新目录0755/文件0644、用www身份核对读取；不递归修改整个站点或私有数据根。

本次修复未加DDL，仍`0016_backup_quarantine`。最终更新前一致备份`ff301d6b-6b9c-4d9e-8d54-c2f8d0fa3b69`已校验，5文件/186993B；旧指针/env/manifest在`/root/workspace/backups/flowtrace-qianji-20261024T130322Z`，最初Alpha材料另在`flowtrace-qianji-20261024T125008Z`。仅切换本项目程序/Web软链、开启诊断并重启API/worker，未改其他站点、路由和证书；旧版本保留，没有实际执行回退。若需程序回退，先停这两项服务、核对备份记录的原指针及schema，再原子恢复匹配指针/env并启动检查，不恢复旧数据库覆盖新增账目。

升级在开发仓库完成明确改动及针对性验证，构建新的独立wheel/客户端，记录源码、锁及hash；上传新版本目录，不覆盖现有版本。先建立一致备份与私有配置备份，在隔离目标验证需要的迁移/恢复，再受控停止FlowTrace服务、显式迁移、原子切换current、启动并验证ready与原身份/账务。没有自动降级数据库；新schema不兼容时不能只换回旧wheel。

回退本次全新服务可停止FlowTrace API/worker及两个timer，保留本库/资料/备份/版本，撤回本次独立Nginx文件并`nginx -t`后reload，再通过宝塔及OpenWrt仅撤回本次18473规则。不要回滚整个主机防火墙快照、停止其他PG/容器或恢复其他项目。以上是预案，本次没有执行删除或回退。

完整限制以[工作区待办](../../AI/modules/workspace.md#当前缺口)为准。同版隔离服务真实IAB旅程与正式域名TLS/API/日志已分开验证，未执行真实私人账本生产导入；独立外网、完整Windows原生旅程与整机重启仍待验，本轮Android测试取消。当前交付Alpha，不代表钱迹全部功能完成。
