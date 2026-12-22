# GNSSAgent 的 CCU 部署

CCU 使用 Linux x86-64。仓库的 [CCU 部署目录](../build/dist/install/CCU/) 仅包含 Scheduler 元数据和启停脚本。

1. 在仓库根目录运行 `make -f build/make/makefile_CCU`，生成 `release/GNSSAgent-CCU`。
2. 将该可执行文件与 `build/dist/install/CCU/` 内的六个 Shell 脚本和 `teds_meta.yaml` 放入同一服务目录。打包时保留脚本和程序的执行权限，不将二进制文件提交到仓库。
3. Scheduler 按 `teds_meta.yaml` 调用 `start.sh`、`stop.sh`。在服务目录执行 `sh servicectl.sh status` 可查询状态。程序日志写入相对于服务目录的 `../Logs/GNSSAgent/gnssagent.log`。

CCU 的 `priority=130`、`start_priority=30`、`start_delay_ms=0`。本机按启动优先级从小到大启动，GNSSAgent 排在 UPS 和 LRS 之前。Scheduler 为 GNSSAgent 预留 Web 端口 `18023` 和路径 `/gnssagent/`。当前程序没有对应的 HTTP 页面。打包平台如果重新生成 `teds_meta.yaml`，请核对包内的进程名、仲裁优先级、启动参数和 Web 配置。

在仓库根目录运行 `sh tests/ccu.test.sh` 可以检查脚本语法和元数据。Linux 测试机安装 Go 和 `flock` 并具备读取进程信息的权限后，可运行 `sh tests/ccu.test.sh --lifecycle`。这项测试在临时目录构建一个模拟程序，验证启停、重复启动和 PID 记录恢复，不占用业务端口。
