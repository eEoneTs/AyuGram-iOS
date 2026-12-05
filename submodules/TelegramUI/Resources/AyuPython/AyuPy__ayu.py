import sys
import builtins
from browser import window
import javascript

_native = window.__ayu
_JSON = javascript.JSON
_callbacks = {}
_timers = {}
_seq = [0]
state = {
    "plugin": None,
    "plugin_class": None,
    "module": None,
    "meta": {},
    "hooks": {},
    "menu": {},
    "actions": [],
    "settings": None,
    "cleanups": [],
    "loaded": False,
    "language": "en",
    "account": 0,
    "me": 0,
}


def to_json(value):
    return _JSON.stringify(plain(value))


def from_json(text):
    if text is None or text == "":
        return None
    return _JSON.parse(text)


def plain(value):
    if value is None or isinstance(value, (bool, int, float, str)):
        return value
    if isinstance(value, dict):
        return {str(k): plain(v) for k, v in value.items()}
    if isinstance(value, (list, tuple, set)):
        return [plain(v) for v in value]
    if isinstance(value, bytes):
        return value.decode("utf-8", "replace")
    return str(value)


def next_id(prefix):
    _seq[0] += 1
    return prefix + str(_seq[0])


def call(method, *args):
    raw = _native.call(method, to_json(list(args)))
    if raw is None or raw == "":
        return None
    data = from_json(raw)
    if isinstance(data, dict) and data.get("error"):
        raise RuntimeError(str(data.get("error")))
    return data.get("value") if isinstance(data, dict) else None


def call_quiet(method, *args):
    try:
        return call(method, *args)
    except Exception as error:
        log("warn", method + ": " + str(error))
        return None


def call_async(method, args, callback=None):
    cid = next_id("py")
    if callback is not None:
        _callbacks[cid] = callback
    _native.callAsync(method, to_json(list(args)), cid)
    return cid


def resolve(cid, raw, error):
    callback = _callbacks.pop(cid, None)
    if callback is None:
        return
    value = None
    if raw:
        data = from_json(raw)
        value = data.get("value") if isinstance(data, dict) else None
    guard(callback, value, error or None)


def log(level, text):
    try:
        _native.log(str(level), str(text)[:4000])
    except Exception:
        pass


def describe_error(error):
    name = type(error).__name__
    text = str(error)
    lines = []
    tb = getattr(error, "__traceback__", None)
    while tb is not None:
        frame = tb.tb_frame
        code = frame.f_code
        lines.append("  line " + str(tb.tb_lineno) + " in " + str(code.co_name))
        tb = tb.tb_next
    out = name + (": " + text if text else "")
    if lines:
        out = "Traceback:\n" + "\n".join(lines[-8:]) + "\n" + out
    return out


def report(error, where=""):
    log("error", (where + ": " if where else "") + describe_error(error))


def guard(fn, *args, **kwargs):
    if fn is None:
        return None
    try:
        return fn(*args, **kwargs)
    except Exception as error:
        report(error, getattr(fn, "__name__", "callback"))
        return None


def later(fn, ms=0, *args):
    tid = next_id("t")
    _timers[tid] = (fn, args)
    window.setTimeout(lambda: _fire(tid), max(0, int(ms)))
    return tid


def cancel(tid):
    _timers.pop(tid, None)


def _fire(tid):
    entry = _timers.pop(tid, None)
    if entry is None:
        return
    fn, args = entry
    guard(fn, *args)


def sleep(seconds):
    try:
        ms = int(float(seconds) * 1000)
    except Exception:
        ms = 0
    if ms > 0:
        _native.sleep(ms)


def http(request):
    raw = _native.http(to_json(request))
    data = from_json(raw) if raw else None
    if not isinstance(data, dict):
        return {"error": "no response"}
    return data


def setting(key, default=None):
    value = call_quiet("kv.get", "s:" + str(key))
    return default if value is None else value


def set_setting(key, value):
    call_quiet("kv.set", "s:" + str(key), plain(value))


def all_settings():
    keys = call_quiet("kv.keys", "s:") or []
    out = {}
    for key in keys:
        out[key[2:]] = call_quiet("kv.get", key)
    return out


def _print(*args, sep=" ", end="\n", file=None, flush=False):
    log("info", sep.join(str(a) for a in args))


class _Out:
    def __init__(self, level):
        self.level = level
        self.buffer = ""

    def write(self, text):
        self.buffer += str(text)
        while "\n" in self.buffer:
            line, self.buffer = self.buffer.split("\n", 1)
            if line.strip():
                log(self.level, line)
        return len(text)

    def flush(self):
        if self.buffer.strip():
            log(self.level, self.buffer)
        self.buffer = ""

    def isatty(self):
        return False


def _patch_os(os):
    def makedirs(path, mode=511, exist_ok=False):
        return None

    def mkdir(path, mode=511, *args, **kwargs):
        return None

    def listdir(path="."):
        return []

    def remove(path, *args, **kwargs):
        return None

    for name, value in (("makedirs", makedirs), ("mkdir", mkdir), ("listdir", listdir), ("remove", remove), ("unlink", remove), ("rmdir", remove)):
        if not hasattr(os, name):
            setattr(os, name, value)
    if not hasattr(os, "environ"):
        os.environ = {}
    if not hasattr(os, "sep"):
        os.sep = "/"


def boot():
    builtins.print = _print
    sys.stdout = _Out("info")
    sys.stderr = _Out("warn")
    import time
    time.sleep = sleep
    import os
    _patch_os(os)
    import _ayu_fs
    _ayu_fs.install()
    import _ayu_java
    _ayu_java.install()
    info = call_quiet("sdk.host") or {}
    state["language"] = str(info.get("language") or "en")
    state["me"] = int(info.get("me") or 0)


def _find_plugin_class(module):
    import base_plugin
    found = None
    for value in list(vars(module).values()):
        if isinstance(value, type) and issubclass(value, base_plugin.BasePlugin) and value is not base_plugin.BasePlugin:
            if getattr(value, "__module__", None) in (module.__name__, module.__dict__.get("__name__")):
                found = value
    return found


def load_plugin(source, meta_json, module_name):
    meta = from_json(meta_json) or {}
    state["meta"] = meta
    try:
        import _ayu_java
        import base_plugin
        for name in ("BasePlugin", "HookResult", "HookStrategy", "MenuItemData", "MenuItemType", "AppEvent", "MethodHook", "MethodReplacement"):
            setattr(builtins, name, getattr(base_plugin, name))
        _ayu_java.prepare(source)
        module = __import__(module_name)
    except Exception as error:
        report(error, "load")
        return to_json({"ok": False, "error": describe_error(error)})
    state["module"] = module
    cls = _find_plugin_class(module)
    if cls is None:
        return to_json({"ok": False, "error": "no BasePlugin subclass"})
    state["plugin_class"] = cls
    try:
        plugin = cls()
    except Exception as error:
        report(error, "init")
        return to_json({"ok": False, "error": describe_error(error)})
    plugin.id = str(module.__dict__.get("__id__") or meta.get("id") or "")
    declared = module.__dict__.get("__name__")
    plugin.name = str(declared if declared and declared != module_name else meta.get("name") or plugin.id)
    plugin.description = str(module.__dict__.get("__description__") or "")
    plugin.author = str(module.__dict__.get("__author__") or "")
    plugin.version = str(module.__dict__.get("__version__") or "1.0")
    plugin.icon = module.__dict__.get("__icon__")
    plugin.min_version = str(module.__dict__.get("__min_version__") or "")
    plugin.enabled = True
    state["plugin"] = plugin
    try:
        plugin.on_plugin_load()
        plugin.initialized = True
    except Exception as error:
        report(error, "on_plugin_load")
        plugin.error_message = describe_error(error)
    state["loaded"] = True
    try:
        has_settings = len(plugin.create_settings() or []) > 0
    except Exception as error:
        report(error, "create_settings")
        has_settings = False
    if has_settings or state["actions"]:
        call_quiet("py.settingsAvailable", True)
    return to_json({"ok": True, "settings": has_settings, "error": plugin.error_message})


def unload_plugin():
    plugin = state.get("plugin")
    if plugin is not None:
        guard(plugin.on_plugin_unload)
        for cleanup in list(state["cleanups"]):
            guard(cleanup)
        plugin.enabled = False
    state["cleanups"] = []
    _timers.clear()
    _callbacks.clear()


def dispatch_event(name, raw):
    plugin = state.get("plugin")
    if plugin is None:
        return
    data = from_json(raw) or {}
    import base_plugin
    if name == "app.foreground":
        guard(plugin.on_app_event, base_plugin.AppEvent.RESUME)
    elif name == "app.background":
        guard(plugin.on_app_event, base_plugin.AppEvent.PAUSE)
    elif name == "message.received":
        names = [h for h in state["hooks"] if "updateNewMessage" in h or "updateNewChannelMessage" in h or "updateShortMessage" in h or h == "*"]
        if not names:
            return
        import client_utils
        update = client_utils._make_update(data)
        for hook in names:
            guard(plugin.on_update_hook, hook if hook != "*" else "TL_updateNewMessage", state["account"], update)


def dispatch_hook(name, raw):
    entry = state["menu"].get(name)
    if entry is None:
        return
    data = from_json(raw) or {}
    import client_utils
    context = client_utils._menu_context(data)
    guard(entry.on_click, context)


def dispatch_intercept(name, raw):
    data = from_json(raw) or {}
    plugin = state.get("plugin")
    if plugin is None or name != "message.beforeSend" or "on_send_message_hook" not in state["hooks"]:
        return to_json({"cancel": False, "data": data})
    import client_utils
    import base_plugin
    params = client_utils._send_params(data)
    original = params.message
    try:
        result = plugin.on_send_message_hook(state["account"], params)
    except Exception as error:
        report(error, "on_send_message_hook")
        return to_json({"cancel": False, "data": data})
    if result is None:
        return to_json({"cancel": False, "data": data})
    strategy = getattr(result, "strategy", None)
    if strategy == base_plugin.HookStrategy.CANCEL:
        return to_json({"cancel": True, "reason": ""})
    if strategy in (base_plugin.HookStrategy.MODIFY, base_plugin.HookStrategy.MODIFY_FINAL):
        updated = getattr(result, "params", None) or params
        text = getattr(updated, "message", None)
        if text is None:
            text = getattr(updated, "caption", None)
        out = dict(data)
        if isinstance(text, str):
            out["text"] = text
        entities = client_utils._entities_out(getattr(updated, "entities", None))
        if entities is not None:
            out["entities"] = entities
        elif isinstance(text, str) and text != original:
            out["entities"] = []
        return to_json({"cancel": False, "data": out})
    return to_json({"cancel": False, "data": data})


def _settings_list(path):
    plugin = state.get("plugin")
    if plugin is None:
        return []
    items = plugin.create_settings() or []
    for index in path:
        try:
            item = items[int(index)]
        except Exception:
            return []
        maker = getattr(item, "create_sub_fragment", None)
        if maker is None:
            return []
        items = maker() or []
    return list(items)


def settings_schema(path_json):
    path = from_json(path_json) or []
    try:
        items = _settings_list(path)
    except Exception as error:
        report(error, "create_settings")
        items = []
    out = []
    for index, item in enumerate(items):
        kind = getattr(item, "type", None) or type(item).__name__.lower()
        entry = {"index": index, "type": str(kind)}
        for field in ("key", "text", "subtext", "hint", "default", "items", "accent", "red", "multiline", "max_length"):
            if hasattr(item, field):
                value = getattr(item, field)
                if value is not None:
                    entry[field] = plain(value)
        if getattr(item, "create_sub_fragment", None) is not None:
            entry["sub"] = True
        if getattr(item, "on_click", None) is not None:
            entry["clickable"] = True
        key = getattr(item, "key", None)
        if key:
            entry["value"] = plain(setting(key, getattr(item, "default", None)))
        out.append(entry)
    if not path:
        for action in state["actions"]:
            out.append({"index": -1, "type": "action", "id": action[0], "text": action[1].text, "subtext": getattr(action[1], "subtext", None)})
    return to_json(out)


def _find_by_key(items, key):
    for item in items:
        if getattr(item, "key", None) == key:
            return item
        maker = getattr(item, "create_sub_fragment", None)
        if maker is not None:
            try:
                found = _find_by_key(maker() or [], key)
            except Exception:
                found = None
            if found is not None:
                return found
    return None


def setting_changed(key, raw):
    value = from_json(raw)
    set_setting(key, value)
    plugin = state.get("plugin")
    if plugin is None:
        return
    try:
        item = _find_by_key(plugin.create_settings() or [], key)
    except Exception:
        item = None
    if item is not None and getattr(item, "on_change", None) is not None:
        guard(item.on_change, value)


def setting_clicked(path_json):
    path = from_json(path_json) or []
    if not path:
        return
    try:
        items = _settings_list(path[:-1])
        item = items[int(path[-1])]
    except Exception:
        return
    handler = getattr(item, "on_click", None)
    if handler is not None:
        import _ayu_java
        guard(handler, _ayu_java.phantom("android.view.View")())


def run_action(action_id):
    for entry in state["actions"]:
        if entry[0] == action_id:
            import client_utils
            context = client_utils._menu_context({"dialogId": call_quiet("messages.currentDialog") or 0})
            guard(entry[1].on_click, context)
            return
