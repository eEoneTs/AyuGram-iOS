import _ayu
import builtins

_real_open = builtins.open


def _b64encode(data):
    import base64
    return base64.b64encode(data).decode("ascii")


def _b64decode(text):
    import base64
    return base64.b64decode(text)


def norm(path):
    if hasattr(path, "__fspath__"):
        path = path.__fspath__()
    if isinstance(path, bytes):
        path = path.decode("utf-8", "replace")
    return str(path)


def stat(path):
    value = _ayu.call_quiet("fs.stat", norm(path)) or {}
    return value


def exists(path):
    return bool(stat(path).get("exists"))


def isdir(path):
    value = stat(path)
    return bool(value.get("exists") and value.get("dir"))


def isfile(path):
    value = stat(path)
    return bool(value.get("exists") and not value.get("dir"))


def getsize(path):
    value = stat(path)
    if not value.get("exists"):
        raise FileNotFoundError(norm(path))
    return int(value.get("size") or 0)


def read_bytes(path):
    value = _ayu.call_quiet("fs.read", norm(path))
    if value is None:
        raise FileNotFoundError(norm(path))
    return _b64decode(value)


def write_bytes(path, data, append=False):
    _ayu.call("fs.write", norm(path), _b64encode(bytes(data)), bool(append))


def listdir(path="."):
    return list(_ayu.call_quiet("fs.list", norm(path)) or [])


def remove(path, *args, **kwargs):
    _ayu.call_quiet("fs.delete", norm(path))


def makedirs(path, mode=511, exist_ok=False):
    _ayu.call_quiet("fs.mkdir", norm(path))


class VirtualFile:
    def __init__(self, path, mode="r", encoding=None, errors=None, newline=None):
        self.name = norm(path)
        self.mode = mode
        self.encoding = encoding or "utf-8"
        self.errors = errors or "strict"
        self.binary = "b" in mode
        self.closed = False
        self.writing = any(flag in mode for flag in ("w", "a", "x", "+"))
        self.appending = "a" in mode
        self.position = 0
        self.buffer = b""
        if "r" in mode or ("+" in mode and "w" not in mode):
            self.buffer = read_bytes(self.name)
        elif "x" in mode and exists(self.name):
            raise FileExistsError(self.name)
        if self.appending:
            try:
                self.buffer = read_bytes(self.name)
            except FileNotFoundError:
                self.buffer = b""
            self.position = len(self.buffer)
        self.dirty = "w" in mode

    def _decode(self, data):
        return data.decode(self.encoding, self.errors)

    def read(self, size=-1):
        if size is None or size < 0:
            data = self.buffer[self.position:]
        else:
            data = self.buffer[self.position:self.position + size]
        self.position += len(data)
        return data if self.binary else self._decode(data)

    def readline(self, size=-1):
        end = self.buffer.find(b"\n", self.position)
        stop = len(self.buffer) if end == -1 else end + 1
        if size is not None and size >= 0:
            stop = min(stop, self.position + size)
        data = self.buffer[self.position:stop]
        self.position = stop
        return data if self.binary else self._decode(data)

    def readlines(self, hint=-1):
        lines = []
        while self.position < len(self.buffer):
            lines.append(self.readline())
        return lines

    def __iter__(self):
        return iter(self.readlines())

    def write(self, data):
        if not self.writing:
            raise OSError("file not open for writing")
        raw = data if isinstance(data, (bytes, bytearray)) else str(data).encode(self.encoding, self.errors)
        raw = bytes(raw)
        self.buffer = self.buffer[:self.position] + raw + self.buffer[self.position + len(raw):]
        self.position += len(raw)
        self.dirty = True
        return len(data)

    def writelines(self, lines):
        for line in lines:
            self.write(line)

    def seek(self, offset, whence=0):
        if whence == 1:
            self.position += offset
        elif whence == 2:
            self.position = len(self.buffer) + offset
        else:
            self.position = offset
        self.position = max(0, self.position)
        return self.position

    def tell(self):
        return self.position

    def truncate(self, size=None):
        self.buffer = self.buffer[:self.position if size is None else size]
        self.dirty = True

    def flush(self):
        if self.writing and self.dirty:
            write_bytes(self.name, self.buffer)
            self.dirty = False

    def close(self):
        if not self.closed:
            self.flush()
            self.closed = True

    def fileno(self):
        return 3

    def readable(self):
        return "r" in self.mode or "+" in self.mode

    def writable(self):
        return self.writing

    def seekable(self):
        return True

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.close()
        return False


def open_file(file, mode="r", buffering=-1, encoding=None, errors=None, newline=None, closefd=True, opener=None):
    if isinstance(file, int):
        return _real_open(file, mode)
    return VirtualFile(file, mode, encoding, errors, newline)


def install():
    builtins.open = open_file
    import io
    io.open = open_file
    import os
    os.listdir = listdir
    os.remove = remove
    os.unlink = remove
    os.rmdir = remove
    os.makedirs = makedirs
    os.mkdir = makedirs
    os.path.exists = exists
    os.path.isfile = isfile
    os.path.isdir = isdir
    os.path.getsize = getsize
    try:
        import tempfile
        tempfile.gettempdir = lambda: "/tmp"
        tempfile.tempdir = "/tmp"
    except Exception:
        pass
