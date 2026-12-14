# ServerDock 项目进度

## 2026-12-14 · macOS 与 Agent 操作体验

- 目标：检查 Mac 日常操作和 Agent 通过 serverdock CLI 操作的实际体验，修复可复现的问题并验证兼容性。
- 基线：当前分支 `optimize/monitoring-refresh`，HEAD `e846e2f`，已安装版本 1.5.4（20）。已有未提交的监控、钥匙串、小组件和测试改动，详见 DEVELOPMENT_STATUS.md，保留原状并单独核对本轮差异。
- 已修复 exec 缺少服务器时的非法切片、参数报错混入纯文本、子命令帮助被识别为服务器、非零状态输出丢失。新增 `help --json`、`exec SERVER --stdin` 和流量能力标记。单文件下载免遍历目录，上传失败等待清理临时文件。
- 已通过签名 Release 构建。首轮临时本机 SSH 测试通过 26 个 XCTest 和 104 个 Swift Testing 测试；隔离 CLI 完成 18 项检查，包括命令双流、退出码、二进制下载和上传失败清理。未对线上主机或云 API 作写入。Mac 自带 find 和 ln 缺少 Linux 专用参数，未据此判定 Linux 列目录、上传成功。
- 下一步：按用户补充要求打磨 Mac 总览、侧栏和文件页，验证其深浅色、图表与交互，再核对本地签名及应用版本。
- Git：origin/main 对应基线，本轮按现有 optimize/monitoring-refresh 分支分组提交，不合并到 main，不发布 Release。
