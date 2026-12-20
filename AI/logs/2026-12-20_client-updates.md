# 2026-12-20 主服务器发布与客户端更新

> **任务**
> - 标识：client-updates
> - 状态：进行中

## 背景

用户要求“给我的软件加一个更新功能 每次推送新版本把新版本文件上传主服务器 用户弹窗提示更新,从主服务器拉取文件然后自动更新”，随后确认“发布首版更新包及清单，同时更新生产网页”。起点为 Windows 上的 main `ec02d67`，已有其他会话的钱迹和后台变更。通过 Paseo 协调，先由其他会话发布 0.1.3+4 和后台，再用同一把生产锁发布 0.1.4+5 的静态文件，保留实际后端和数据库。关联[生产发布规则](../../deployment/linux/README.md#正式版本发布)。

## 行为变化

原生客户端从官方 HTTPS 入口匿名获取签名清单，有新版本时显示更新内容和大小。支持推迟、手动复查、下载进度和失败重试。Windows 使用独立助手核验并在父进程退出后切换程序目录，Android 交系统确认。Web 复用完整离线包、跨窗口准备及草稿写入保护。

## 影响文件

客户端启动、设置、更新提示、原生运行器、Web 更新壳、Windows 打包、更新发布工具及测试。私钥由发布电脑的 Windows 当前用户 DPAPI 加密保存，仓库和发行包只带公钥。

## 已执行验证

- `git status --short --branch`、`git log` 和生产入口只读核对。与钱迹、后台、整套发布三个会话确认边界，未重置其他改动。
- 首次定向分析发现一个非 const 字体引用和三处括号问题，修复后 `flutter --no-version-check analyze --no-pub lib test/updates` 无问题。`flutter --no-version-check test --no-pub --reporter expanded test/updates test/ui test/app test/widget_test.dart test/windows test/preferences test/protection test/data/update_preparation_test.dart` 66 项通过。
- 单独的旧版本演练快照只在忽略目录里把更新源指向本机并允许 Android 回环 HTTP。Windows x64 Release 与内置助手打包成功。Android 首次用 --no-pub 的 Java 注册列表仍包含 integration_test，改由 Release 构建刷新插件列表，模拟器用 x64 APK 构建成功，证书和 .dev 身份通过 aapt、apksigner 核对。演练候选不对外发布。

## 未执行验证

此阶段尚未切换生产，后续验证及最终回执在本任务续记。
