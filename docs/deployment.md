# GNSSAgent 的 CCU 部署

## 构建与打包

CCU 对应 Linux x86-64。以下入口单独构建 CCU，任选其一即可。

| 环境 | 构建入口 |
| --- | --- |
| Linux 或 Git Bash | `sh build/build_linux.sh` |
| Linux 构建平台 | `make -f build/make/makefile_CCU` |
| Windows | 双击 [build_linux.bat](../build/build_linux.bat)，或执行 `./build/powershell/build.ps1 -CcuOnly` |

构建前只清空 `bin/linux_x64/`，保留根部的空 `.gitkeep`。编译成功后从 [CCU 部署目录](../build/dist/install/CCU/) 复制两个脚本。Git 忽略生成文件。其他设备继续输出到 `release/`。PowerShell 显式指定 `-OutputDirectory` 时沿用原有的二进制导出方式，不清空自定义目录。

打包平台从 `bin/linux_x64/` 收集下列程序和脚本，保留执行权限，跳过 `.gitkeep`。按 CCU 模板生成同层的 `teds_meta.yaml`。

```text
resources/
├── GNSSAgent-CCU
├── start.sh
├── stop.sh
└── teds_meta.yaml
```

## Scheduler 启停

Scheduler 在资源目录中调用 `sh start.sh`。脚本检查同目录的程序、创建日志目录，传入 `--log-file`，分离标准流，使用 `nohup` 在后台启动后立即返回。程序自行轮转 `../Logs/GNSSAgent/gnssagent.log`。GNSSAgent 沿用自身启动参数，无需 GoLinker 注册。

Scheduler 在启动脚本退出后 5 秒内核对 `process_name` 是否恰好匹配一个 `GNSSAgent-CCU` 进程，负责防重复启动、监管与恢复。请通过 Scheduler 启停，结合本次程序日志判断是否正常运行。常规停止由 Scheduler 核实 PID 和启动时间后发送 SIGTERM，5 秒后仍未退出则发 SIGKILL。

`stop.sh` 为元数据必填的旧部署迁移入口。脚本只读兼容旧 `gnssagent.pid`，依据 Linux `/proc` 校验当前包的程序路径和进程身份。发送 SIGTERM 后最多等待 15 秒，仍是同一进程才发送 SIGKILL。两个脚本均不新建 PID 文件或锁文件。

CCU 的 `priority=130`、`start_priority=30`、`start_delay_ms=0`。本机按启动优先级从小到大启动，GNSSAgent 排在 UPS 和 LRS 之前。Scheduler 为 GNSSAgent 预留 Web 端口 `18023` 和路径 `/gnssagent/`。当前程序没有对应的 HTTP 页面。打包平台如果重新生成 `teds_meta.yaml`，请核对包内的进程名、仲裁优先级、启动参数和 Web 配置。

## 验证

在仓库根目录执行 `sh tests/ccu.test.sh`，检查脚本语法、元数据、日志参数和启动交接。Linux 测试机安装 Go 且可读取 `/proc` 时可执行 `sh tests/ccu.test.sh --lifecycle`。该测试在临时目录启动模拟程序，验证直接接收 SIGTERM 和旧部署迁移，不使用业务端口。
