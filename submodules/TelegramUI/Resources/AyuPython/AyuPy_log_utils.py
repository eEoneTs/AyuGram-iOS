import _ayu


class Logger:
    def __init__(self, name="plugin"):
        self.name = name

    def _write(self, level, args):
        if len(args) > 1 and isinstance(args[0], str) and "%" in args[0]:
            try:
                text = args[0] % tuple(args[1:])
            except Exception:
                text = " ".join(str(a) for a in args)
        else:
            text = " ".join(str(a) for a in args)
        _ayu.log(level, "[" + str(self.name) + "] " + text)

    def debug(self, *args, **kwargs):
        pass

    def info(self, *args, **kwargs):
        self._write("info", args)

    def warning(self, *args, **kwargs):
        self._write("warn", args)

    def warn(self, *args, **kwargs):
        self._write("warn", args)

    def error(self, *args, **kwargs):
        self._write("error", args)

    def exception(self, *args, **kwargs):
        self._write("error", args)


def log(*args, **kwargs):
    _ayu.log("info", " ".join(str(a) for a in args))


def get_logger(name="plugin"):
    return Logger(name)
