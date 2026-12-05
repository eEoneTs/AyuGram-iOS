import _ayu
import _ayu_java


class OnClickListener:
    def __init__(self, fn):
        self.fn = fn

    def onClick(self, view=None):
        _ayu.guard(self.fn, view)


class OnLongClickListener:
    def __init__(self, fn):
        self.fn = fn

    def onLongClick(self, view=None):
        _ayu.guard(self.fn, view)
        return True


def run_on_ui_thread(func, delay=0):
    _ayu.later(func, int(delay or 0))


def log(data):
    _ayu.log("info", data)


def copy_to_clipboard(text):
    _ayu.call_quiet("system.clipboardSet", "" if text is None else str(text))
    return True


class _Runnable:
    def __init__(self, fn):
        self.fn = fn

    def run(self):
        _ayu.guard(self.fn)

    def __call__(self):
        self.run()


def R(fn):
    return _Runnable(fn)


def _void_callback(fn):
    def callback(*args):
        _ayu.guard(fn)
    return callback


class OnTouchListener:
    def __init__(self, fn):
        self.fn = fn

    def onTouch(self, view=None, event=None):
        return bool(_ayu.guard(self.fn, view, event))


class OnKeyListener:
    def __init__(self, fn):
        self.fn = fn

    def onKey(self, view=None, code=0, event=None):
        return bool(_ayu.guard(self.fn, view, code, event))


class OnSeekBarChangeListener:
    def __init__(self, *args, **kwargs):
        pass


def dp(value):
    return _ayu_java.AndroidUtilities.dp(value)


def get_string(*args):
    return _ayu_java.LocaleController.getString(*args)
