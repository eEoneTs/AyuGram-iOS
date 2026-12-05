class _Item:
    type = "item"

    def __repr__(self):
        return type(self).__name__ + "(" + str(getattr(self, "text", "")) + ")"


class Header(_Item):
    type = "header"

    def __init__(self, text="", **kwargs):
        self.text = text


class Divider(_Item):
    type = "divider"

    def __init__(self, text=None, **kwargs):
        self.text = text


class Switch(_Item):
    type = "switch"

    def __init__(self, key, text, default=False, subtext=None, icon=None, on_change=None, on_long_click=None, link_alias=None, **kwargs):
        self.key = key
        self.text = text
        self.default = bool(default)
        self.subtext = subtext
        self.icon = icon
        self.on_change = on_change
        self.on_long_click = on_long_click
        self.link_alias = link_alias


class Selector(_Item):
    type = "selector"

    def __init__(self, key, text, default=0, items=None, icon=None, on_change=None, on_long_click=None, link_alias=None, **kwargs):
        self.key = key
        self.text = text
        self.default = int(default or 0)
        self.items = [str(i) for i in (items or [])]
        self.icon = icon
        self.on_change = on_change
        self.on_long_click = on_long_click
        self.link_alias = link_alias


class Input(_Item):
    type = "input"

    def __init__(self, key, text, default="", subtext=None, icon=None, on_change=None, on_long_click=None, link_alias=None, **kwargs):
        self.key = key
        self.text = text
        self.default = "" if default is None else str(default)
        self.subtext = subtext
        self.icon = icon
        self.on_change = on_change
        self.on_long_click = on_long_click
        self.link_alias = link_alias


class EditText(_Item):
    type = "edit_text"

    def __init__(self, key, hint="", default="", multiline=False, max_length=256, mask=None, on_change=None, **kwargs):
        self.key = key
        self.hint = hint
        self.text = hint
        self.default = "" if default is None else str(default)
        self.multiline = bool(multiline)
        self.max_length = int(max_length or 256)
        self.mask = mask
        self.on_change = on_change


class Text(_Item):
    type = "text"

    def __init__(self, text="", subtext=None, icon=None, accent=False, red=False, on_click=None, create_sub_fragment=None, on_long_click=None, link_alias=None, **kwargs):
        self.text = text
        self.subtext = subtext
        self.icon = icon
        self.accent = bool(accent)
        self.red = bool(red)
        self.on_click = on_click
        self.create_sub_fragment = create_sub_fragment
        self.on_long_click = on_long_click
        self.link_alias = link_alias


class Custom(_Item):
    type = "custom"

    def __init__(self, item=None, view=None, factory=None, factory_args=None, on_click=None, on_long_click=None, create_sub_fragment=None, link_alias=None, **kwargs):
        self.item = item
        self.view = view
        self.factory = factory
        self.factory_args = factory_args
        self.on_click = on_click
        self.on_long_click = on_long_click
        self.create_sub_fragment = create_sub_fragment
        self.link_alias = link_alias
        self.text = str(kwargs.get("text") or "")


class SimpleSettingFactory:
    def __init__(self, *args, **kwargs):
        self.args = args

    def release(self):
        pass

    def __call__(self, *args, create_sub_fragment=None, link_alias=None):
        return Custom(create_sub_fragment=create_sub_fragment, link_alias=link_alias)
