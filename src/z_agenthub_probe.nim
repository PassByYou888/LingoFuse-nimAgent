## z_agenthub_probe.nim -- interoperability probe for LingoFuse-nimAgent.

import std/[json, os, strutils]
import z_agenthub

type
  ProbeOptions = object
    endpoint: string
    appName: string
    token: string
    timeoutMs: int
    sessionId: string
    title: string
    keepSession: bool
    deleteSession: bool
    chat: string
    help: bool

proc envOr(name, fallback: string): string =
  let value = getEnv(name).strip()
  if value.len > 0: value else: fallback

proc parseIntOr(value: string; fallback: int): int =
  try: parseInt(value) except ValueError: fallback

proc parseArgs(): ProbeOptions =
  result.endpoint = envOr("Z_AGENTHUB_ENDPOINT", DefaultEndpoint)
  result.appName = envOr("Z_AGENTHUB_APP", DefaultAppName)
  result.token = envOr("Z_AGENTHUB_TOKEN", "")
  result.timeoutMs = 10000
  result.sessionId = envOr("Z_AGENTHUB_SESSION", "")
  result.title = "nim-agent probe"
  var i = 1
  while i <= paramCount():
    let arg = paramStr(i)
    if arg == "--help" or arg == "-h":
      result.help = true
    elif arg == "--keep-session":
      result.keepSession = true
    elif arg == "--delete-session":
      result.deleteSession = true
    elif arg.startsWith("--"):
      var key = arg[2 .. ^1]
      var value = ""
      let eq = key.find('=')
      if eq >= 0:
        value = key[eq + 1 .. ^1]
        key = key[0 ..< eq]
      else:
        if i >= paramCount():
          raise newException(ValueError, "missing value for --" & key)
        inc i
        value = paramStr(i)
      case key
      of "endpoint": result.endpoint = value
      of "app": result.appName = value
      of "token": result.token = value
      of "timeout": result.timeoutMs = parseIntOr(value, 0)
      of "session": result.sessionId = value
      of "title": result.title = value
      of "chat": result.chat = value
      else:
        raise newException(ValueError, "unknown option --" & key)
    else:
      raise newException(ValueError, "unexpected argument: " & arg)
    inc i

proc usage() =
  stderr.writeLine("Usage: z_agenthub_probe [--endpoint ADDR] [--app APP] [--token TOKEN]")
  stderr.writeLine("  [--timeout MS] [--session ID] [--title TEXT] [--keep-session]")
  stderr.writeLine("  [--chat MESSAGE] [--delete-session]")

proc hasKeyBool(node: JsonNode; key: string): bool =
  node != nil and node.kind == JObject and node.hasKey(key) and
    node[key].kind == JBool and node[key].getBool

proc stringField(node: JsonNode; key: string): string =
  if node != nil and node.kind == JObject and node.hasKey(key) and
     node[key].kind == JString:
    node[key].getStr
  else:
    ""

proc arrayLen(node: JsonNode; key: string): int =
  if node != nil and node.kind == JObject and node.hasKey(key) and
     node[key].kind == JArray:
    node[key].len
  else:
    0

proc runProbe(opts: ProbeOptions): JsonNode =
  let timeoutMs = if opts.timeoutMs <= 0: 10000 else: opts.timeoutMs
  let client = newClient(Options(
    endpoint: opts.endpoint,
    appName: opts.appName,
    timeoutMs: timeoutMs,
    token: opts.token
  ))
  defer: client.close()

  client.connect()
  let info = client.serviceInfo()
  let health = client.health()
  let manifest = client.manifest()
  let tools = client.tools()

  var sessionId = opts.sessionId.strip()
  var createdHere = false
  if sessionId.len == 0:
    let created = client.createSession(opts.title, "default")
    sessionId = created.id
    createdHere = true

  let session = client.getSession(sessionId)
  let listed = client.listSessions(100)
  var listContains = false
  for item in listed.sessions:
    if item.id == sessionId:
      listContains = true
      break

  result = newJObject()
  result["language"] = %"nim"
  result["client"] = %"LingoFuse-nimAgent"
  result["endpoint"] = %opts.endpoint
  result["app"] = %opts.appName
  result["service"] = %stringField(info, "name")
  result["version"] = %stringField(info, "version")
  result["app_name"] = %stringField(info, "app_name")
  result["apis_count"] = %arrayLen(info, "apis")
  result["health_ok"] = %hasKeyBool(health, "ok")
  result["manifest_kind"] = %stringField(manifest, "kind")
  result["tools_count"] = %arrayLen(tools, "tools")
  result["session_id"] = %session.id
  result["session_title"] = %session.title
  result["session_ok"] = %(session.id == sessionId)
  result["list_count"] = %listed.count
  result["list_contains_session"] = %listContains
  result["roundtrip"] = %true

  if opts.chat.strip().len > 0:
    try:
      var chatOpts = ChatOptions()
      chatOpts.sessionId = sessionId
      chatOpts.wait = true
      let chatResult = client.chat(opts.chat, chatOpts)
      result["chat_ok"] = %true
      result["chat_task_id"] = %chatResult.taskId
      result["chat_answer"] = %chatResult.answer
    except CatchableError as e:
      result["chat_ok"] = %false
      result["chat_error"] = %e.msg

  if (createdHere and not opts.keepSession) or opts.deleteSession:
    client.deleteSession(sessionId)
    result["session_deleted"] = %true

proc main() =
  try:
    let opts = parseArgs()
    if opts.help:
      usage()
      return
    let result = runProbe(opts)
    echo result
  except APIError as e:
    stderr.writeLine("[nim-agent probe] ERROR: " & e.msg &
      " (code=" & e.code & ", api=" & e.api & ")")
    quit(1)
  except CatchableError as e:
    stderr.writeLine("[nim-agent probe] ERROR: " & e.msg)
    quit(2)

main()