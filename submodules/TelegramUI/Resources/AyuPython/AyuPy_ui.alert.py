import _ayu


class AlertDialogBuilder:
    ALERT_TYPE_MESSAGE = 0
    ALERT_TYPE_SPINNER = 1
    ALERT_TYPE_LOADING = 2
    ALERT_TYPE_SPINNER_DETAIL = 3
    BUTTON_POSITIVE = -1
    BUTTON_NEGATIVE = -2
    BUTTON_NEUTRAL = -3

    def __init__(self, context=None, progress_style=0, resources_provider=None):
        self.context = context
        self.progress_style = progress_style
        self.title = ""
        self.message = ""
        self.buttons = []
        self.items = None
        self.items_listener = None
        self.red = set()
        self.cancelable = True
        self.on_dismiss = None
        self.on_cancel = None
        self.showing = False
        self.view = None

    def get_context(self):
        return self.context

    def get_dialog(self):
        return self

    def set_title(self, title):
        self.title = "" if title is None else str(title)
        return self

    def set_message(self, message):
        self.message = "" if message is None else str(message)
        return self

    def set_message_text_view_clickable(self, clickable):
        return self

    def _button(self, which, text, listener):
        self.buttons = [b for b in self.buttons if b[0] != which]
        self.buttons.append((which, str(text), listener))
        return self

    def set_positive_button(self, text, listener=None):
        return self._button(self.BUTTON_POSITIVE, text, listener)

    def set_negative_button(self, text, listener=None):
        return self._button(self.BUTTON_NEGATIVE, text, listener)

    def set_neutral_button(self, text, listener=None):
        return self._button(self.BUTTON_NEUTRAL, text, listener)

    def make_button_red(self, button_type):
        self.red.add(button_type)
        return self

    def set_on_back_button_listener(self, listener):
        return self

    def set_view(self, view, height=-2):
        self.view = view
        return self

    def set_items(self, items, listener=None, icons=None):
        self.items = [str(i) for i in (items or [])]
        self.items_listener = listener
        return self

    def set_on_dismiss_listener(self, listener):
        self.on_dismiss = listener
        return self

    def set_on_cancel_listener(self, listener):
        self.on_cancel = listener
        return self

    def set_cancelable(self, cancelable):
        self.cancelable = bool(cancelable)
        return self

    def set_canceled_on_touch_outside(self, value):
        return self

    def set_top_image(self, *args):
        return self

    def set_top_drawable(self, *args):
        return self

    def set_top_animation(self, *args, **kwargs):
        return self

    def set_top_animation_is_new(self, *args):
        return self

    def set_dim_enabled(self, *args):
        return self

    def set_dialog_button_color_key(self, *args):
        return self

    def set_blurred_background(self, *args, **kwargs):
        return self

    def create(self):
        return self

    def is_showing(self):
        return self.showing

    def dismiss(self):
        self.showing = False

    def show(self):
        if self.progress_style != self.ALERT_TYPE_MESSAGE:
            self.showing = True
            if self.title or self.message:
                _ayu.call_quiet("ui.toast", self.title or self.message)
            return self
        labels = []
        actions = []
        if self.items:
            for index, item in enumerate(self.items):
                labels.append(item)
                actions.append(("item", index))
        order = {self.BUTTON_POSITIVE: 0, self.BUTTON_NEUTRAL: 1, self.BUTTON_NEGATIVE: 2}
        for which, text, listener in sorted(self.buttons, key=lambda b: order.get(b[0], 3)):
            labels.append(text)
            actions.append(("button", which, listener))
        if not labels:
            labels.append("OK")
            actions.append(("button", self.BUTTON_POSITIVE, None))
        self.showing = True
        reds = [i for i, a in enumerate(actions) if a[0] == "button" and a[1] in self.red]

        def done(value, error=None):
            self.showing = False
            index = value if isinstance(value, int) else -1
            if 0 <= index < len(actions):
                action = actions[index]
                if action[0] == "item":
                    if self.items_listener is not None:
                        _ayu.guard(self.items_listener, self, action[1])
                elif action[2] is not None:
                    _ayu.guard(action[2], self, action[1])
            elif self.on_cancel is not None:
                _ayu.guard(self.on_cancel, self)
            if self.on_dismiss is not None:
                _ayu.guard(self.on_dismiss, self)
        _ayu.call_async("ui.dialog", [{"title": self.title, "text": self.message, "buttons": labels, "destructive": reds, "cancel": self.cancelable}], done)
        return self
