import _ayu
from enum import Enum


class HookStrategy(Enum):
    CANCEL = "cancel"
    MODIFY = "modify"
    DEFAULT = "default"
    MODIFY_FINAL = "modify_final"


class IntentHookType(Enum):
    BEFORE = 0
    AFTER = 1


class AppEvent(Enum):
    START = "start"
    STOP = "stop"
    PAUSE = "pause"
    RESUME = "resume"


class MenuItemType(Enum):
    MESSAGE_CONTEXT_MENU = "message_context_menu"
    DRAWER_MENU = "drawer_menu"
    MAIN_MENU = "main_menu"
    CHAT_ACTION_MENU = "chat_action_menu"
    PROFILE_ACTION_MENU = "profile_action_menu"


class HookResult:
    def __init__(self, strategy=HookStrategy.DEFAULT, request=None, response=None, update=None, updates=None, error=None, params=None):
        self.strategy = strategy
        self.request = request
        self.response = response
        self.update = update
        self.updates = updates
        self.error = error
        self.params = params

    def __repr__(self):
        return "HookResult(strategy=" + str(self.strategy) + ")"


class MenuItemData:
    def __init__(self, menu_type, text, on_click, item_id=None, icon=None, subtext=None, condition=None, priority=0, on_long_click=None):
        self.menu_type = menu_type
        self.text = text
        self.on_click = on_click
        self.item_id = item_id
        self.icon = icon
        self.subtext = subtext
        self.condition = condition
        self.priority = priority
        self.on_long_click = on_long_click


class PluginMetadata:
    def __init__(self, id="", name="", description="", author="", version="", icon="", min_version="", requirements=None):
        self.id = id
        self.name = name
        self.description = description
        self.author = author
        self.version = version
        self.icon = icon
        self.min_version = min_version
        self.requirements = requirements or []


class PluginError(Exception):
    def __init__(self, message, plugin_id=None):
        super().__init__(message)
        self.plugin_id = plugin_id


class XposedHook:
    pass


class MethodHook(XposedHook):
    def before_hooked_method(self, param):
        pass

    def after_hooked_method(self, param):
        pass


class MethodReplacement(XposedHook):
    def replace_hooked_method(self, param):
        return None


import _ayu_java
HookFilter = _ayu_java.phantom("com.exteragram.messenger.plugins.hooks.HookFilter")
PluginsConstants = _ayu_java.phantom("com.exteragram.messenger.plugins.PluginsConstants")
PluginsController = _ayu_java.phantom("com.exteragram.messenger.plugins.PluginsController")


class HookFilterData:
    def __init__(self, filter_type="", arg_index=None, or_filters=None, mvel_expression=None, instance_of=None, object=None):
        self.filter_type = filter_type
        self.arg_index = arg_index
        self.or_filters = or_filters
        self.mvel_expression = mvel_expression
        self.instance_of = instance_of
        self.object = object


def hook_filters(*filters):
    def decorator(func):
        return func
    return decorator


class _Unhook:
    def __init__(self, label):
        self.label = label

    def unhook(self):
        pass

    def remove(self):
        pass


def _unsupported(plugin, what):
    key = "java:" + what
    if key not in _ayu.state["hooks"]:
        _ayu.state["hooks"][key] = True
        _ayu.log("warn", what + " works only on Android and is skipped on iOS")


class BasePlugin:
    def __init__(self):
        self.id = ""
        self.name = ""
        self.description = ""
        self.author = ""
        self.min_version = ""
        self.version = ""
        self.requirements = []
        self.icon = None
        self.error_message = None
        self.enabled = False
        self.initialized = False

    def stop_event(self):
        return None

    def register_cleanup(self, cleanup):
        _ayu.state["cleanups"].append(cleanup)
        return cleanup

    def on_plugin_load(self):
        pass

    def on_plugin_unload(self):
        pass

    def create_settings(self):
        return []

    def on_app_event(self, event_type):
        pass

    def pre_request_hook(self, request_name, account, request):
        return HookResult()

    def post_request_hook(self, request_name, account, response, error):
        return HookResult()

    def on_update_hook(self, update_name, account, update):
        return HookResult()

    def on_updates_hook(self, container_name, account, updates):
        return HookResult()

    def on_send_message_hook(self, account, params):
        return HookResult()

    def add_hook(self, name, match_substring=False, priority=0):
        if not name:
            return
        _ayu.state["hooks"][str(name)] = priority
        if "updateNewMessage" in name or "updateNewChannelMessage" in name or "updateShortMessage" in name:
            _ayu.call_quiet("events.subscribe", "message.received")

    def add_on_send_message_hook(self, priority=0):
        _ayu.state["hooks"]["on_send_message_hook"] = priority
        _ayu.call_quiet("intercept.register", "message.beforeSend")

    def remove_hook(self, name):
        _ayu.state["hooks"].pop(str(name), None)

    def add_file_hook(self, file_info):
        _unsupported(self, "add_file_hook")
        return None

    def remove_file_hook(self, ext, secret):
        pass

    def add_intent_hook(self, info, type):
        _unsupported(self, "add_intent_hook")
        return None

    def remove_intent_hook(self, handler_id):
        pass

    def get_setting(self, key, default=None):
        return _ayu.setting(key, default)

    def set_setting(self, key, value, reload_settings=False):
        _ayu.set_setting(key, value)

    def export_settings(self):
        return _ayu.all_settings()

    def import_settings(self, settings, reload_settings=True):
        for key, value in dict(settings or {}).items():
            _ayu.set_setting(key, value)

    @property
    def logger(self):
        import log_utils
        return log_utils.Logger(self.id or "plugin")

    def log(self, message):
        _ayu.log("info", "[" + str(self.id) + "] " + str(message))

    def client(self, account=None):
        import client_utils
        return client_utils.get_client(account)

    def add_menu_item(self, menu_item_data):
        if menu_item_data is None:
            return None
        item_id = str(menu_item_data.item_id or _ayu.next_id("menu"))
        menu_type = getattr(menu_item_data.menu_type, "value", menu_item_data.menu_type)
        _ayu.state["menu"][item_id] = menu_item_data
        if menu_type == MenuItemType.MESSAGE_CONTEXT_MENU.value:
            _ayu.call_quiet("menu.addItem", {"id": item_id, "title": str(menu_item_data.text), "hookName": item_id, "locations": ["message"]})
        elif menu_type in (MenuItemType.CHAT_ACTION_MENU.value, MenuItemType.PROFILE_ACTION_MENU.value):
            _ayu.call_quiet("menu.addItem", {"id": item_id, "title": str(menu_item_data.text), "hookName": item_id, "locations": ["profile"]})
        else:
            _ayu.state["actions"] = [a for a in _ayu.state["actions"] if a[0] != item_id]
            _ayu.state["actions"].append((item_id, menu_item_data))
            _ayu.call_quiet("py.settingsAvailable", True)
        return item_id

    def remove_menu_item(self, item_id):
        _ayu.state["menu"].pop(item_id, None)
        _ayu.state["actions"] = [a for a in _ayu.state["actions"] if a[0] != item_id]
        _ayu.call_quiet("menu.removeItem", str(item_id))
        return True

    def hook_method(self, *args, **kwargs):
        _unsupported(self, "hook_method")
        return _Unhook("hook_method")

    def hook_all_methods(self, *args, **kwargs):
        _unsupported(self, "hook_all_methods")
        return []

    def hook_all_constructors(self, *args, **kwargs):
        _unsupported(self, "hook_all_constructors")
        return []

    def unhook_method(self, *args, **kwargs):
        pass

    def hook_call_site(self, *args, **kwargs):
        _unsupported(self, "hook_call_site")
        return _Unhook("hook_call_site")

    def hook_field_read(self, *args, **kwargs):
        _unsupported(self, "hook_field_read")
        return _Unhook("hook_field_read")

    def hook_field_write(self, *args, **kwargs):
        _unsupported(self, "hook_field_write")
        return _Unhook("hook_field_write")

    def hook_string_constant(self, *args, **kwargs):
        _unsupported(self, "hook_string_constant")
        return _Unhook("hook_string_constant")

    def hook_return_value(self, *args, **kwargs):
        _unsupported(self, "hook_return_value")
        return _Unhook("hook_return_value")

    def add_autoupdater_task(self, *args, **kwargs):
        return None

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        if name.startswith("hook_") or name.startswith("add_") or name.startswith("remove_"):
            def missing(*args, **kwargs):
                _unsupported(self, name)
                return None
            return missing
        raise AttributeError(name)
