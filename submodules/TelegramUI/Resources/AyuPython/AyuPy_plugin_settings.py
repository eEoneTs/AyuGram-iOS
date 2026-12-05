import _ayu


def get_setting(plugin_id, key, default=None):
    return _ayu.setting(key, default)


def set_setting(plugin_id, key, value):
    _ayu.set_setting(key, value)


def get_all_settings(plugin_id):
    return _ayu.all_settings()
