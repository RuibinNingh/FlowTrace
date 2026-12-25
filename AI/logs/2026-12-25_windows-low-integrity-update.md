# 2026-12-25 Windows 低完整性目录的更新与启动

> **任务**
> - 标识：windows-low-integrity-update
> - 状态：已交付

## 背景

用户反馈桌面上的 0.1.5+6 每次更新都失败，初步怀疑杀毒软件；确认原因后又提出“别人也会有这个现象 / 如何根治”。基线 `4828b4f`，Windows 11，直接在本机排查。

用户桌面带可继承的 `Low Mandatory Level` 标签，来源未查明。Windows 按 exe 文件的标签降低进程权限。更新目录 `FlowTrace-update-*` 建在安装目录旁，继承了这个标签，助手看不到正常级别的父进程，`Process.GetProcessById` 抛 `ArgumentException`。桌面留下的四次失败记录都是这个异常。用同一探针只改标签，在“文档”和桌面都能双向复现。随后用户提出“能不能类似搞一个专门的升级程序 / 申请管理员权限之类的 / 不然太麻烦了”。实测本机管理员令牌同样带 `new-process-min` 策略，放在低完整性目录里的 exe 以管理员身份运行仍会被降权。因此改由系统目录里的 `icacls` 在用户确认后修改标签，安装程序平时不需要管理员。

Defender 未运行，火绒日志没有拦截或隔离流迹的记录。2026-12-23 新解压的程序报“无法锁定数据目录”是同一标签造成的，当时只修了安装目录。

## 行为变化

- 更新前先检查新建的更新目录。级别偏低时改为正常级别，助手和新版文件随之继承。改不了时不下载，提示使用安装程序。
- 只处理安装目录旁名为 `FlowTrace-update-*` 的普通目录，不改桌面、上级目录或安装目录的标签。
- 新增单文件安装程序 `FlowTrace-<版本>-windows-x64-setup.exe`，内含同一份 Windows ZIP。安装到 `%LOCALAPPDATA%\Programs\FlowTrace`，在桌面和开始菜单建“流迹”快捷方式。安装前请求关闭正在运行的流迹，关不掉就停止；拒绝降级；已有目录移到旁边的 `FlowTrace-update-*/previous`，不删除。
- 流迹或安装程序在低完整性目录里被降权时，弹窗说明原因。用户点“确定”并通过 Windows 管理员确认后，只解除流迹自己的文件夹或安装程序文件的限制，再次打开即可。程序直接散放在桌面、文档、下载或用户根目录时不改这些目录，提示使用安装程序。
- 发布流程增加可选产物 `windows_setup`，校验它内含同一份 ZIP。没有该项的旧清单仍有效。
- 助手的 `failed` 写入完整异常，失败提示不再让用户检查目录是否可写。

## 影响文件

- `apps/flowtrace/windows/runner/`：新增 `integrity.*`，通道增加 `prepareUpdateDirectory`，启动失败时说明原因。
- `apps/flowtrace/lib/platform/updates/updates_native.dart`、`deployment/windows/FlowTrace.Update.cs`：准备目录、提示与失败记录。
- `deployment/windows/FlowTrace.Setup.cs`、`FlowTrace.Setup.manifest`、`Package-FlowTrace.ps1`：安装程序及打包；解包、校验和换目录复用更新助手。
- `deployment/updates/`：签名、上传、公开和核验安装程序。
- `tests/e2e/windows/`：新增 `test_setup.py`、`test_low_integrity.py` 与探针；从 `test_native_directory.py` 提取编译器查找函数供两者共用。
- `apps/flowtrace/test/updates/update_folder_test.dart`：准备失败时不下载、不留目录。
- 客户端更新、Windows 模块及两份 Windows 手册。

## 已执行验证

- `flutter test --no-pub test/updates test/data/update_preparation_test.dart test/windows`：26 项通过。`flutter analyze --no-pub lib/platform test/updates` 无问题。
- `python -m pytest -q tests/e2e/windows/test_low_integrity.py tests/e2e/windows/test_update_rollback.py`：4 项通过。低完整性目录中不处理标签时重现 `ArgumentException`，处理后换包成功且新目录为正常级别。
- `test_native_directory.py` 提取函数后重跑通过。
- `python -m pytest -q deployment/updates tests/e2e/windows/test_setup.py tests/e2e/windows/test_low_integrity.py tests/e2e/windows/test_update_rollback.py`：40 项通过。覆盖全新安装、覆盖升级、拒绝降级、程序未关闭时不替换、低完整性目录中拒绝安装及解除后安装。
- 实际打包 `0.1.9+6` 安装程序并在窗口中完成安装；快捷方式和经资源管理器打开分别核对。
- 低完整性目录中的安装程序和流迹：由用户通过两次真实的管理员确认后均解除限制并正常打开，上级目录标签未变。
- 用修复后的代码构建并打包临时的 `0.1.9+6`，使用隔离资料目录。放在低完整性上级目录中，通过界面从正式服务器更新到 `0.2.0+7` 并自动重启，新 exe 为正常级别，上级目录标签未变。
- 对照：原版 0.1.5+6 的副本放在普通目录，可正常更新到 `0.2.0+7`。

## 未执行验证

- 本任务内未发布，随后随 `0.2.1+8` 上线，见[发布记录](2026-12-25_update-check-after-sync.md)。已安装的 0.1.4 至 0.2.0 仍使用旧更新逻辑，在这类目录里需先手动换位置。
- 未改动用户桌面的标签，也未更新用户的正式安装。安装到默认位置的完整流程未在本机执行，以免在发布前动到真实账本；目录、快捷方式和打开步骤已分别验证。
- 安装程序没有签名，也没有在 Windows 的“应用”列表登记卸载项。
- 未覆盖 Windows 10、没有权限修改标签的目录，以及从修复版更新到修复版。
