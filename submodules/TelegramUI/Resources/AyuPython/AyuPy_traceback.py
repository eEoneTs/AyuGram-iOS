import sys
import _ayu


def _lines(error):
    if error is None:
        return ["NoneType: None\n"]
    return [_ayu.describe_error(error) + "\n"]


def format_exc(limit=None, chain=True):
    return "".join(_lines(sys.exc_info()[1]))


def print_exc(limit=None, file=None, chain=True):
    _ayu.log("error", format_exc())


def format_exception(exc, value=None, tb=None, limit=None, chain=True):
    error = value if value is not None else exc
    if isinstance(error, type):
        error = None
    return _lines(error)


def print_exception(exc, value=None, tb=None, limit=None, file=None, chain=True):
    _ayu.log("error", "".join(format_exception(exc, value, tb)))


def format_exception_only(exc, value=None):
    error = value if value is not None else exc
    if isinstance(error, type):
        return [error.__name__ + "\n"]
    return [type(error).__name__ + ": " + str(error) + "\n"]


def format_tb(tb, limit=None):
    out = []
    while tb is not None:
        out.append("  line " + str(tb.tb_lineno) + " in " + str(tb.tb_frame.f_code.co_name) + "\n")
        tb = tb.tb_next
    return out


def print_tb(tb, limit=None, file=None):
    _ayu.log("error", "".join(format_tb(tb)))


def format_stack(f=None, limit=None):
    return []


def print_stack(f=None, limit=None, file=None):
    pass


def extract_stack(f=None, limit=None):
    return []


def extract_tb(tb, limit=None):
    return []


class TracebackException:
    def __init__(self, exc_type, exc_value, exc_traceback, **kwargs):
        self.exc_type = exc_type
        self.exc_value = exc_value

    @classmethod
    def from_exception(cls, exc, **kwargs):
        return cls(type(exc), exc, getattr(exc, "__traceback__", None))

    def format(self, chain=True):
        return iter(_lines(self.exc_value))

    def format_exception_only(self):
        return iter(format_exception_only(self.exc_value))
