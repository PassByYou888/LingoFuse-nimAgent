## z_agenthub.nim -- official Nim client for the unified Z-AgentHub
## LingoFuse JSON protocol.
##
## The client speaks the same `ipc:z_agenthub` / `ZAgentHub` JSON contract as
## the other official clients: 22 APIs and 21 tools exposed by Z-AgentHub.

import std/[json, strutils]
import lingofuse

const
  DefaultEndpoint* = "ipc:z_agenthub"
  DefaultAppName* = "ZAgentHub"
  DefaultTimeoutMs* = 10000

type
  Options* = object
    endpoint*: string
    appName*: string
    timeoutMs*: int
    token*: string

  APIError* = object of CatchableError
    api*: string
    code*: string
    status*: int
    payload*: JsonNode

  Session* = object
    id*: string
    title*: string
    agent*: string
    createdAt*: string
    updatedAt*: string
    messages*: JsonNode

  SessionList* = object
    sessions*: seq[Session]
    count*: int

  Task* = object
    id*: string
    status*: string
    error*: string
    answer*: string
    result*: JsonNode

  ChatOptions* = object
    sessionId*: string
    agent*: string
    wait*: bool = true

  ChatResult* = object
    sessionId*: string
    taskId*: string
    answer*: string
    task*: Task

  Transport* = ref object of RootObj
    ## Abstract IPC transport; inject a fake for unit tests.

  LingoFuseTransport* = ref object of Transport
    opts: Options
    opened: bool

  Client* = ref object
    opts: Options
    transport: Transport

proc makeAPIError(api, code, message: string; status = 0; payload: JsonNode = nil): ref APIError =
  result = newException(APIError, message)
  result.api = api
  result.code = code
  result.status = status
  result.payload = payload

proc defaultOptions*(): Options =
  Options(endpoint: DefaultEndpoint, appName: DefaultAppName,
          timeoutMs: DefaultTimeoutMs, token: "")

proc normalizeOptions(opts: Options): Options =
  result = opts
  result.endpoint = opts.endpoint.strip()
  if result.endpoint.len == 0: result.endpoint = DefaultEndpoint
  result.appName = opts.appName.strip()
  if result.appName.len == 0: result.appName = DefaultAppName
  if result.timeoutMs <= 0: result.timeoutMs = DefaultTimeoutMs
  result.token = opts.token.strip()

proc getStr(node: JsonNode; key: string; fallback = ""): string =
  if node == nil or node.kind != JObject or not node.hasKey(key): return fallback
  let value = node[key]
  if value.kind == JString: value.getStr else: fallback

proc getInt(node: JsonNode; key: string; fallback = 0): int =
  if node == nil or node.kind != JObject or not node.hasKey(key): return fallback
  let value = node[key]
  case value.kind
  of JInt: int(value.getBiggestInt)
  of JFloat: int(value.getFloat)
  of JString:
    try: parseInt(value.getStr) except ValueError: fallback
  else: fallback

proc decodeSession(raw: JsonNode; api: string): Session =
  if raw == nil or raw.kind != JObject:
    raise makeAPIError(api, "INVALID_RESPONSE", "session is not a JSON object")
  result = Session(
    id: getStr(raw, "id"),
    title: getStr(raw, "title"),
    agent: getStr(raw, "agent"),
    createdAt: getStr(raw, "created_at"),
    updatedAt: getStr(raw, "updated_at"),
    messages: if raw.hasKey("messages"): raw["messages"] else: newJArray()
  )

proc decodeTask(raw: JsonNode): Task =
  result = Task(
    id: getStr(raw, "id"),
    status: getStr(raw, "status"),
    error: getStr(raw, "error"),
    answer: getStr(raw, "answer"),
    result: if raw != nil and raw.kind == JObject and raw.hasKey("result"): raw["result"] else: nil
  )

# ---------------------------------------------------------------------------
# Transport
# ---------------------------------------------------------------------------

method call*(self: Transport; apiName: string; payload: JsonNode;
             timeoutMs: int): JsonNode {.base.} =
  raise makeAPIError(apiName, "TRANSPORT_ERROR", "transport is not implemented")

method close*(self: Transport) {.base.} = discard

proc open(self: LingoFuseTransport) =
  if self.opened: return
  if not isLoaded():
    raise makeAPIError("", "LIBRARY_ERROR", "cannot load LingoFuse native library")
  let timeout = max(self.opts.timeoutMs, 5000)
  setQuiet(true)
  setConsoleOutput(false)
  setOverlapConnection(true)
  setWaitConnectionReadyOk(true)
  setWaitConnectionTimeout(uint64(timeout))
  resetPrepare()
  if prepareClient(self.opts.endpoint, nil) < 0:
    raise makeAPIError("", "CONNECT_FAILED",
      "prepareClient rejected endpoint " & self.opts.endpoint)
  discard prepareDone()
  if not mainThreadActive():
    raise makeAPIError("", "CONNECT_FAILED", "LingoFuse main thread is not running")
  if not waitForApi(self.opts.appName, "service_info", timeout):
    raise makeAPIError("service_info", "CONNECT_TIMEOUT",
      "target application '" & self.opts.appName & "' is not visible")
  self.opened = true

method call*(self: LingoFuseTransport; apiName: string; payload: JsonNode;
             timeoutMs: int): JsonNode =
  self.open()
  var p: DataHandle = nil
  var r: DataHandle = nil
  try:
    p = newDataHandle(apiName)
    p.writeJson(payload)
    r = call(self.opts.appName, p, uint64(timeoutMs))
  except LfError as e:
    if r != nil: r.close()
    if p != nil: p.close()
    raise makeAPIError(apiName, "CALL_FAILED", e.msg)
  if r == nil or r.isNil or r.size <= 0:
    if r != nil: r.close()
    p.close()
    raise makeAPIError(apiName, "CALL_TIMEOUT",
      "API timed out or target unreachable")
  try:
    result = r.readJson()
  except LfError as e:
    raise makeAPIError(apiName, "INVALID_RESPONSE", e.msg)
  finally:
    r.close()
    p.close()

method close*(self: LingoFuseTransport) =
  if not self.opened: return
  try: clearNetworkEvents() except LfError: discard
  try: exitMainThread() except LfError: discard
  try: shutdown() except LfError: discard
  self.opened = false

# ---------------------------------------------------------------------------
# Client
# ---------------------------------------------------------------------------

proc newClient*(opts: Options): Client =
  Client(opts: normalizeOptions(opts))

proc newDefaultClient*(): Client =
  newClient(defaultOptions())

proc options*(client: Client): Options = client.opts

proc setTransport*(client: Client; transport: Transport) =
  client.transport = transport

proc connect*(client: Client) =
  if client.transport != nil: return
  let tr = LingoFuseTransport(opts: client.opts)
  tr.open()
  client.transport = tr

proc close*(client: Client) =
  if client.transport != nil:
    let tr = client.transport
    client.transport = nil
    tr.close()

proc ensureTransport(client: Client): Transport =
  if client.transport == nil:
    let tr = LingoFuseTransport(opts: client.opts)
    tr.open()
    client.transport = tr
  client.transport

proc callRaw*(client: Client; apiName: string;
              payload: JsonNode = nil): JsonNode =
  let name = apiName.strip()
  if name.len == 0:
    raise makeAPIError("", "INVALID_ARGUMENT", "api name must not be empty")
  let tr = client.ensureTransport()
  var request = newJObject()
  if payload != nil:
    if payload.kind != JObject:
      raise makeAPIError(name, "INVALID_ARGUMENT", "payload must be a JSON object")
    for key, value in payload.pairs:
      request[key] = value
  if client.opts.token.len > 0 and not request.hasKey("token"):
    request["token"] = %client.opts.token
  tr.call(name, request, client.opts.timeoutMs)

proc requestData(client: Client; apiName: string;
                 payload: JsonNode = nil): JsonNode =
  let raw = client.callRaw(apiName, payload)
  if raw == nil or raw.kind != JObject:
    raise makeAPIError(apiName, "INVALID_RESPONSE", "response is not a JSON object", 0, raw)
  if not raw.hasKey("ok") or raw["ok"].kind != JBool:
    raise makeAPIError(apiName, "INVALID_RESPONSE", "response is missing the ok field", 0, raw)
  if not raw["ok"].getBool:
    var message = getStr(raw, "error")
    if message.len == 0: message = "API " & apiName & " failed"
    raise makeAPIError(apiName, "API_ERROR", message, getInt(raw, "status"), raw)
  if not raw.hasKey("data") or raw["data"].kind == JNull:
    return newJObject()
  if raw["data"].kind != JObject:
    raise makeAPIError(apiName, "INVALID_RESPONSE", "data field is not a JSON object", 0, raw)
  raw["data"]

proc serviceInfo*(client: Client): JsonNode =
  let raw = client.callRaw("service_info")
  if raw != nil and raw.kind == JObject and raw.hasKey("ok") and
     raw["ok"].kind == JBool and not raw["ok"].getBool:
    var message = getStr(raw, "error")
    if message.len == 0: message = "service_info failed"
    raise makeAPIError("service_info", "API_ERROR", message, getInt(raw, "status"), raw)
  raw

proc health*(client: Client): JsonNode =
  client.requestData("health")

proc manifest*(client: Client): JsonNode =
  client.requestData("manifest")

proc tools*(client: Client): JsonNode =
  client.requestData("tools")

proc createSession*(client: Client; title: string; agent = "default"): Session =
  var agentName = agent.strip()
  if agentName.len == 0: agentName = "default"
  let data = client.requestData("create_session",
    %*{"title": title, "agent": agentName})
  if not data.hasKey("session") or data["session"].kind != JObject:
    raise makeAPIError("create_session", "INVALID_RESPONSE", "response contains no session")
  result = decodeSession(data["session"], "create_session")
  if result.id.strip().len == 0:
    raise makeAPIError("create_session", "INVALID_RESPONSE", "session id is empty")

proc listSessions*(client: Client; limit = 0): SessionList =
  var payload = newJObject()
  if limit > 0: payload["limit"] = %limit
  let data = client.requestData("list_sessions", payload)
  result.sessions = @[]
  if data.hasKey("sessions") and data["sessions"].kind == JArray:
    for item in data["sessions"].items:
      result.sessions.add(decodeSession(item, "list_sessions"))
  result.count = getInt(data, "count")
  if result.count == 0: result.count = result.sessions.len

proc getSession*(client: Client; sessionId: string): Session =
  let data = client.requestData("get_session", %*{"session_id": sessionId})
  if not data.hasKey("session") or data["session"].kind != JObject:
    raise makeAPIError("get_session", "INVALID_RESPONSE", "response contains no session")
  result = decodeSession(data["session"], "get_session")
  if result.id.strip().len == 0:
    raise makeAPIError("get_session", "INVALID_RESPONSE", "session id is empty")

proc deleteSession*(client: Client; sessionId: string) =
  discard client.requestData("delete_session", %*{"session_id": sessionId})

proc extractAnswer*(task: Task): string =
  if task.result != nil and task.result.kind == JObject and
     task.result.hasKey("answer") and task.result["answer"].kind == JString:
    return task.result["answer"].getStr
  task.answer

proc chat*(client: Client; message: string;
           opts: ChatOptions = ChatOptions()): ChatResult =
  var payload = %*{"message": message, "wait": opts.wait}
  if opts.sessionId.strip().len > 0:
    payload["session_id"] = %opts.sessionId.strip()
  if opts.agent.strip().len > 0:
    payload["agent"] = %opts.agent.strip()
  let data = client.requestData("chat", payload)
  var task = Task()
  if data.hasKey("task") and data["task"].kind == JObject:
    task = decodeTask(data["task"])
  var taskId = getStr(data, "task_id")
  if taskId.len == 0: taskId = task.id
  if taskId.len == 0:
    raise makeAPIError("chat", "INVALID_RESPONSE", "chat returned no task id")
  if task.id.len == 0: task.id = taskId
  result = ChatResult(
    sessionId: getStr(data, "session_id"),
    taskId: taskId,
    task: task,
    answer: extractAnswer(task)
  )