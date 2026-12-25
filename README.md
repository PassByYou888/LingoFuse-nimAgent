# LingoFuse-nimAgent

> **Z-series open-source navigation**: this project is part of the Z-series open-source ecosystem. Project entry [github.com/PassByYou888/Z-AgentHub](https://github.com/PassByYou888/Z-AgentHub) · Capability and download overview [zpascal.net](https://zpascal.net/) · Desktop workbench [Z-Studio](https://zpascal.net/zstudio.html) · GitHub [@PassByYou888](https://github.com/PassByYou888) · Feedback [Issues](https://github.com/PassByYou888/LingoFuse-nimAgent/issues)

> Chinese version: [readme_zh.md](readme_zh.md) | English version: [readme.md](readme.md)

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

## Licensing and legal risk self-assessment checklist

> This checklist is an engineering self-assessment. It is not legal advice and does not warrant clean title; read the root `LICENSE`, `THIRD_PARTY_NOTICES.md` and `LICENSES/` before use or distribution.

- **Root license**: MIT (see the root `LICENSE`); third-party components (if any) retain their own licenses.
- **Source redistribution**: keep the root `LICENSE`, copyright notices, source-file headers and third-party license notices; when modifying third-party files, keep the original notices and state the changes.
- **Binary and model distribution**: ship this repository's license and third-party notices with the package; if Release assets contain third-party libraries or models, attach their full license texts and attribution as required upstream.
- **Commercial / closed-source distribution**: you may use the original parts after retaining the copyright and license notices; if GPL/LGPL/proprietary third-party files are included, check their obligations item by item and replace them or obtain a license first.
- **Patents and standards**: where codecs, algorithms, models or industry standards are involved, the repository license grants no patent license; perform your own FTO / patent assessment before commercial distribution.
- **No warranty**: the software is provided "as is", without warranties of merchantability, fitness for a particular purpose or non-infringement; use at your own risk.
- **Conclusion**: if you cannot accept any residual risk above, replace the relevant components, obtain a license, or stop using or distributing the project.
