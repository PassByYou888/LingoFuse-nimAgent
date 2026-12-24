# LingoFuse-nimAgent

**Z-AgentHub** 统一 LingoFuse JSON 协议的官方 **Nim** 客户端。默认连接 `ipc:z_agenthub` / `ZAgentHub`，提供会话、聊天、工具、健康检查、能力清单和原始 API 调用。

- 语言：Nim 2.x（ORC 内存模型）
- 传输：内置 LingoFuse Nim 绑定，走 IPC
- 协议：Z-AgentHub 1.1.x（22 APIs / 21 tools）
- 依赖：不依赖第三方 Nimble 包

## 架构

```mermaid
flowchart LR
  App["Nim 应用"] --> Client["ZAgentHub Client"]
  Client --> Transport["Transport"]
  Transport --> LF["LingoFuse IPC"]
  LF --> Hub["Z-AgentHub"]
  Hub --> S["会话 / 聊天 / 工具"]
  Client -. 单元测试 .-> Fake["FakeTransport"]
```

本客户端与 Pascal、C++、C#、TypeScript、Go、Rust、Java、Python、Ruby、Dart、Elixir 官方客户端使用完全相同的端点和 JSON 信封。

## 环境要求

| 组件 | 要求 |
| --- | --- |
| Nim | 2.0 或更高（已实测 2.4） |
| C 后端 | 带 Windows SDK 头文件的 mingw-w64 gcc |
| 运行时 | LingoFuse x64 运行时 DLL |

构建脚本会从 `LF_NIM`、`LF_GCC_DIR`、`LF_BINARY`、`PATH` 和常见安装位置自动解析工具链与运行时。

## 构建与测试

```powershell
.\build.ps1
.\test.ps1
```

`build.ps1` 生成 `temp\build\z_agenthub_probe.exe` 与 `temp\build\client_self_test.exe`；`test.ps1 -Clean` 会清理并重新构建后执行全部单元检查。

## 快速开始

```nim
import std/json
import z_agenthub

let client = newDefaultClient()
defer: client.close()

client.connect()
let info = client.serviceInfo()
let health = client.health()
let tools = client.tools()

let session = client.createSession("nim demo", "default")
let loaded = client.getSession(session.id)

var opts = ChatOptions()
opts.sessionId = session.id
let reply = client.chat("hello", opts)
echo reply.answer

client.deleteSession(session.id)
```

启用鉴权时设置 token：

```nim
var opts = defaultOptions()
opts.token = "your-token"
let client = newClient(opts)
```

除非请求体已包含 `token` 字段，否则客户端会自动注入配置的 token。

## 客户端 API

| API | 用途 |
| --- | --- |
| `serviceInfo` | 读取服务名、版本与 API 清单 |
| `health` / `manifest` / `tools` | 读取健康状态与能力清单 |
| `createSession` / `listSessions` | 创建与会话列表 |
| `getSession` / `deleteSession` | 读取与删除单个会话 |
| `chat` | 发送消息并归一化答案 |
| `callRaw` | 直接调用 22 个 API 中的任意一个 |
| `setTransport` | 注入测试用 Transport |

错误以 `APIError` 抛出，包含 `api`、`code`、`status`、`msg` 和 `payload`。业务响应会校验 `ok` 并解包 `data`；`serviceInfo` 直接返回服务对象。

## 探针

```powershell
.\temp\build\z_agenthub_probe.exe --title "Nim Probe" --keep-session
.\temp\build\z_agenthub_probe.exe --session sess_xxx --delete-session
```

支持参数：`--endpoint`、`--app`、`--token`、`--timeout`、`--session`、`--title`、`--keep-session`、`--delete-session`、`--chat`、`--help`。

环境变量默认值：`Z_AGENTHUB_ENDPOINT`、`Z_AGENTHUB_APP`、`Z_AGENTHUB_TOKEN`、`Z_AGENTHUB_SESSION`。

## 互通验证

- 25 项单元检查通过（使用 FakeTransport）。
- 真实 IPC 连接 Z-AgentHub 1.1.1：22 APIs、21 tools、`health_ok = true`。
- 共享会话 `sess_87f8a0c0a520`：Nim 创建 → Go 加入读取 → Nim 读取并删除。

官方客户端已覆盖 Pascal v1/v3、C++、C#/.NET、TypeScript、Go、Rust、Java、Python、Ruby、Dart、Nim、Elixir。

## 目录结构

```text
LingoFuse-nimAgent/
├─ src/z_agenthub.nim          客户端、错误与传输类型
├─ src/z_agenthub_probe.nim    互通探针 CLI
├─ src/lingofuse.nim           内置 LingoFuse Nim 绑定
├─ src/lingofuse/**            绑定子模块
├─ tests/client_self_test.nim  无第三方依赖单元测试
├─ build.ps1                   解析工具链并构建
├─ test.ps1                    构建并运行单元测试
└─ README.md / README_zh.md
```

## 说明与边界

- 已在 Windows x64、Nim 2.4、mingw-w64 gcc 16 与 Z-AgentHub 1.1.1 上验证。
- Linux/macOS 未实测；可通过 `-d:lfDllName=...` 指向对应平台的 LingoFuse 动态库。
- 客户端不负责启动 Hub，请先启动 Z-AgentHub 并保证运行时 DLL 可被加载。
- `chat` 要求响应包含任务 ID，缺失时会抛出 `APIError`。

## 许可证

MIT