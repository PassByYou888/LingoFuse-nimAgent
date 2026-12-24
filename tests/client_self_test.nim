## client_self_test.nim -- dependency-free unit tests for LingoFuse-nimAgent.

import std/[json, strutils]
import z_agenthub

type
  FakeTransport = ref object of Transport
    handler: proc (api: string; payload: JsonNode): JsonNode {.closure.}
    calls: seq[string]
    closed: bool

method call*(self: FakeTransport; apiName: string; payload: JsonNode;
             timeoutMs: int): JsonNode =
  self.calls.add(apiName)
  if self.handler != nil:
    return self.handler(apiName, payload)
  newJObject()

method close*(self: FakeTransport) =
  self.closed = true

var passed = 0
var failed = 0

proc check(name: string; condition: bool) =
  if condition:
    inc passed
    echo "[PASS] ", name
  else:
    inc failed
    echo "[FAIL] ", name

proc envelope(data: JsonNode): JsonNode =
  result = %*{"ok": true, "status": 200, "data": data}

proc makeClient(handler: proc (api: string; payload: JsonNode): JsonNode {.closure.};
                token = "secret-token"): tuple[client: Client, fake: FakeTransport] =
  var opts = defaultOptions()
  opts.token = token
  let client = newClient(opts)
  let fake = FakeTransport(handler: handler)
  client.setTransport(fake)
  (client, fake)

proc testDefaultOptions() =
  let opts = defaultOptions()
  check("default endpoint", opts.endpoint == "ipc:z_agenthub")
  check("default app name", opts.appName == "ZAgentHub")
  check("default timeout", opts.timeoutMs == 10000)
  check("default token empty", opts.token.len == 0)

proc testCustomOptions() =
  let client = newClient(Options(
    endpoint: " ipc:custom_hub ", appName: " CustomHub ",
    timeoutMs: 1234, token: " token-value "))
  let opts = client.options()
  check("custom endpoint/app normalized",
    opts.endpoint == "ipc:custom_hub" and opts.appName == "CustomHub")
  check("custom timeout/token normalized",
    opts.timeoutMs == 1234 and opts.token == "token-value")
  let fallback = newClient(Options(timeoutMs: 0)).options()
  check("non-positive timeout falls back", fallback.timeoutMs == 10000)

proc testServiceInfoDirect() =
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    if api == "service_info":
      %*{"name": "Z-AgentHub", "version": "1.0.0"}
    else:
      newJObject())
  let info = client.serviceInfo()
  check("service_info returns direct object",
    info["name"].getStr == "Z-AgentHub" and info["version"].getStr == "1.0.0")

proc testEnvelopeAndTokenInjection() =
  var seen: JsonNode = nil
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    seen = payload
    envelope(%*{"ok": true}))
  let health = client.health()
  check("envelope data extracted", health["ok"].getBool == true)
  check("token injected", seen != nil and seen["token"].getStr == "secret-token")

proc testCallerTokenWins() =
  var seen: JsonNode = nil
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    seen = payload
    envelope(newJObject()))
  discard client.callRaw("metrics", %*{"token": "caller-token"})
  check("caller token wins",
    seen != nil and seen["token"].getStr == "caller-token")

proc testAPIErrorStatus() =
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    %*{"ok": false, "status": 400, "error": "bad request", "data": %*{}})
  var caught = false
  try:
    discard client.getSession("missing")
  except APIError as e:
    caught = true
    check("APIError status/code/message/api",
      e.status == 400 and e.code == "API_ERROR" and
      e.msg == "bad request" and e.api == "get_session")
  check("APIError raised", caught)

proc testSessionLifecycle() =
  var createPayload: JsonNode = nil
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    case api
    of "create_session":
      createPayload = payload
      envelope(%*{"session": {
        "id": "sess_123", "title": payload["title"],
        "agent": payload["agent"]
      }})
    of "get_session":
      envelope(%*{"session": {"id": payload["session_id"], "title": "nim-demo"}})
    of "list_sessions":
      envelope(%*{"count": 1, "sessions": [
        {"id": "sess_123", "title": "nim-demo"}
      ]})
    of "delete_session":
      envelope(%*{"deleted": true})
    else:
      raise newException(ValueError, "unexpected API " & api))

  let created = client.createSession("nim-demo", "")
  check("create session id/default agent",
    created.id == "sess_123" and created.agent == "default")
  check("create session payload agent default",
    createPayload != nil and createPayload["agent"].getStr == "default")
  let loaded = client.getSession(created.id)
  check("get session", loaded.id == "sess_123" and loaded.title == "nim-demo")
  let listed = client.listSessions(50)
  check("list sessions", listed.count == 1 and listed.sessions.len == 1)
  client.deleteSession(created.id)
  check("delete session completed", true)

proc testChatExtractsNestedAnswer() =
  var seen: JsonNode = nil
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    seen = payload
    envelope(%*{
      "session_id": "sess_123",
      "task_id": "task_456",
      "task": {
        "id": "task_456", "status": "succeeded",
        "result": {"answer": "hello from hub"}
      }
    }))
  var opts = ChatOptions()
  opts.sessionId = "sess_123"
  let result = client.chat("hi", opts)
  check("chat normalized result",
    result.taskId == "task_456" and result.sessionId == "sess_123" and
    result.answer == "hello from hub")
  check("chat payload wait/session",
    seen != nil and seen["wait"].getBool == true and
    seen["session_id"].getStr == "sess_123")

proc testTransportErrorPreserved() =
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    var e = newException(APIError, "transport down")
    e.api = api
    e.code = "CALL_FAILED"
    raise e)
  var caught = false
  try:
    discard client.health()
  except APIError as e:
    caught = true
    check("transport error code preserved", e.code == "CALL_FAILED")
  check("transport error propagated", caught)

proc testChatMissingTaskIdRejected() =
  let (client, _) = makeClient(proc (api: string; payload: JsonNode): JsonNode =
    envelope(%*{"session_id": "sess_123", "task": {"status": "queued"}}))
  var caught = false
  try:
    discard client.chat("hi", ChatOptions(sessionId: "sess_123"))
  except APIError as e:
    caught = true
    check("missing task_id rejected",
      e.code == "INVALID_RESPONSE" and e.msg.contains("no task id"))
  check("missing task_id raised", caught)

proc testCloseIdempotent() =
  let (client, fake) = makeClient(nil, token = "")
  client.connect()
  client.close()
  client.close()
  check("fake transport closed", fake.closed)

testDefaultOptions()
testCustomOptions()
testServiceInfoDirect()
testEnvelopeAndTokenInjection()
testCallerTokenWins()
testAPIErrorStatus()
testSessionLifecycle()
testChatExtractsNestedAnswer()
testTransportErrorPreserved()
testChatMissingTaskIdRejected()
testCloseIdempotent()

echo "passed=", passed, " failed=", failed
if failed > 0:
  quit(1)