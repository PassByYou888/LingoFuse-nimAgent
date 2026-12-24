# LingoFuse-nimAgent

> **Z 系开源项目导航**：本项目属于 Z 系开源生态。项目入口 [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · 能力与下载总览 [zpascal.net](https://zpascal.net/) · 桌面工作台 [Z-Studio](https://zpascal.net/zstudio.html) · 开源主页 [GitHub @PassByYou888](https://github.com/PassByYou888) · 问题反馈 [Issues](https://github.com/PassByYou888/LingoFuse-nimAgent/issues)

English | [简体中文](README_zh.md)

Official **Nim** client for the unified **Z-AgentHub** LingoFuse JSON protocol. It connects to `ipc:z_agenthub` / `ZAgentHub` and exposes sessions, chat, tools, health, manifest and raw API calls through idiomatic Nim types.

- Language: Nim 2.x (ORC memory model)
- Transport: LingoFuse IPC through the vendored Nim binding
- Protocol: Z-AgentHub 1.1.x (22 APIs / 21 tools)
- Package: no third-party Nimble dependencies

<!-- z-agenthub-language-fit-start -->

## Nim: Python-like authoring with a native-sized footprint

Nim fits the gap between a quick script and a heavy service: readable syntax, native binaries and easy C interop. For Agent work, that makes it a good fit for small tool nodes that must run where a Python runtime is unwelcome.

### Tool need: heavyweight option vs. Nim client

| Tool need | Heavy alternative | Nim client |
| --- | --- | --- |
| Small CLI tool | Bundle a runtime | Native binary and IPC |
| C library access | Hand-written FFI layer | Nim binding and C interop |
| Edge helper | Container and daemon | Single executable tool |

### What Nim plus Z-AgentHub gives you

- Write a small Nim CLI, worker or service that connects over LingoFuse and exposes native functions as tools with very few moving parts.
- Keep memory behavior explicit under the ORC model and avoid third-party Nimble dependencies for the client itself.
- Let the Hub own models, sessions and orchestration, so the Nim side stays a focused tool node rather than an Agent framework.

### From a native command to an Agent decision

```mermaid
flowchart LR
    Cmd["CLI or scheduled trigger"] --> Tool["Nim tool executable"]
    Tool -->|"LingoFuse IPC"| Hub["Z-AgentHub session"]
    Hub --> Plan["Plan and tool choice"]
    Plan --> Tool
    Tool --> Result["Native result"]
    Result --> Hub
```

### Where Nim teams normally pay a tax

- Macros and templates are powerful but have a steep learning curve, and examples are uneven across Nim versions.
- Package management and multi-backend builds can behave differently between C, C++ and JavaScript targets.
- Small community size means fewer ready-made libraries, so integration code must be chosen carefully.

Z-AgentHub is the reasoning and session layer; this repository is the typed Nim client, vendored binding and probe. The result is a small native tool node that keeps its dependency surface honest.

---

## Architecture

```mermaid
flowchart LR
  App["Nim application"] --> Client["ZAgentHub Client"]
  Client --> Transport["Transport"]
  Transport --> LF["LingoFuse IPC"]
  LF --> Hub["Z-AgentHub"]
  Hub --> S["Sessions / Chat / Tools"]
  Client -. unit tests .-> Fake["FakeTransport"]
```

The client talks to the same endpoint and JSON envelopes as the Pascal, C++, C#, TypeScript, Go, Rust, Java, Python, Ruby, Dart and Elixir clients.

## Requirements

| Component | Requirement |
| --- | --- |
| Nim | 2.0 or newer (2.4 verified) |
| C backend | mingw-w64 gcc with Windows SDK headers |
| Runtime | LingoFuse x64 runtime DLLs |

The build script resolves Nim, gcc and the runtime automatically from `LF_NIM`, `LF_GCC_DIR`, `LF_BINARY`, `PATH`, and common install locations.

## Build and test

```powershell
.\build.ps1
.\test.ps1
```

`build.ps1` produces `temp\build\z_agenthub_probe.exe` and `temp\build\client_self_test.exe`. `test.ps1 -Clean` rebuilds and runs all unit checks.

## Quick start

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

Set a token when the hub enables authentication:

```nim
var opts = defaultOptions()
opts.token = "your-token"
let client = newClient(opts)
```

The token is added to every request unless the payload already contains a `token` field.

## Client API

| API | Purpose |
| --- | --- |
| `serviceInfo` | Read service name, version and API list |
| `health` / `manifest` / `tools` | Read hub health and capabilities |
| `createSession` / `listSessions` | Create and list sessions |
| `getSession` / `deleteSession` | Read and delete one session |
| `chat` | Send a message and normalize the answer |
| `callRaw` | Call any of the 22 APIs directly |
| `setTransport` | Inject a custom transport for tests |

Errors are raised as `APIError` with `api`, `code`, `status`, `msg` and `payload` fields. Business envelopes are checked for `ok` and unwrapped from `data`; `serviceInfo` returns the direct service object.

## Probe

```powershell
.\temp\build\z_agenthub_probe.exe --title "Nim Probe" --keep-session
.\temp\build\z_agenthub_probe.exe --session sess_xxx --delete-session
```

Supported flags: `--endpoint`, `--app`, `--token`, `--timeout`, `--session`, `--title`, `--keep-session`, `--delete-session`, `--chat`, `--help`.

Environment defaults: `Z_AGENTHUB_ENDPOINT`, `Z_AGENTHUB_APP`, `Z_AGENTHUB_TOKEN`, `Z_AGENTHUB_SESSION`.

## Verified interoperability

- 25 unit checks pass using a fake transport.
- Real IPC against Z-AgentHub 1.1.1 returns 22 APIs, 21 tools, `health_ok = true`.
- Shared session `sess_87f8a0c0a520` was created by Nim, joined by Go, then read and deleted by Nim.

Official client repositories now cover Pascal v1/v3, C++, C#/.NET, TypeScript, Go, Rust, Java, Python, Ruby, Dart, Nim and Elixir.

## Project layout

```text
LingoFuse-nimAgent/
├─ src/z_agenthub.nim          Client, error and transport types
├─ src/z_agenthub_probe.nim    Interoperability probe CLI
├─ src/lingofuse.nim           Vendored LingoFuse Nim binding
├─ src/lingofuse/**            Binding modules
├─ tests/client_self_test.nim  Dependency-free unit checks
├─ build.ps1                   Resolve tools and build binaries
├─ test.ps1                    Rebuild and run unit checks
└─ README.md / README_zh.md
```

## Notes and boundaries

- Verified on Windows x64 with Nim 2.4, mingw-w64 gcc 16 and Z-AgentHub 1.1.1.
- Linux/macOS were not tested; the Nim binding can target another LingoFuse shared library with `-d:lfDllName=...`.
- The client does not spawn a hub; start Z-AgentHub first and make sure its runtime DLLs are reachable.
- `chat` requires a task id in the response and raises `APIError` when it is missing.

## License

MIT

## 授权与法律风险自评清单

> 本清单为工程自评，不构成法律意见，也不构成权利无瑕疵担保；使用或分发前请阅读根 `LICENSE`、`THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。

- **根许可**：MIT（见根目录 `LICENSE`）；第三方组件（如有）保留其原许可。
- **源码再分发**：保留根 `LICENSE`、版权声明、源文件头归属与第三方许可提示；修改第三方文件须保留原声明并注明修改。
- **二进制与模型分发**：随包附带本仓库的许可与第三方声明；若 Release 附件包含第三方库/模型，按上游要求附带其许可全文与归属。
- **商业/闭源分发**：可保留版权与许可声明后使用原创部分；如包含 GPL/LGPL/专有第三方文件，须先逐项核对其义务并替换或取得授权。
- **专利与标准**：如涉及编解码、算法、模型或行业标准，仓库许可不授予专利许可，商业分发前自行做 FTO/专利评估。
- **无担保**：软件按“现状”提供，不附带适销性、特定用途适用性或不侵权担保，使用风险自担。
- **结论**：如不能接受上述任一残余风险，请先替换相关组件、取得授权或停止使用/分发。
