import os
import _ayu


def _base():
    return "/plugins/" + str(_ayu.state["meta"].get("id") or "plugin")


def get_plugins_dir():
    return "/plugins"


def get_cache_dir():
    return _base() + "/cache"


def get_files_dir():
    return _base() + "/files"


def get_images_dir():
    return _base() + "/images"


def ensure_dir_exists(path):
    return path


def list_dir(path, recursive=False, include_files=True, include_dirs=False, extensions=None):
    import _ayu_fs
    out = []
    for name in _ayu_fs.listdir(path):
        full = str(path).rstrip("/") + "/" + name
        is_dir = _ayu_fs.isdir(full)
        if is_dir and include_dirs or (not is_dir and include_files):
            if extensions and not is_dir and not any(name.lower().endswith(e.lower()) for e in extensions):
                continue
            out.append(full)
        if is_dir and recursive:
            out.extend(list_dir(full, True, include_files, include_dirs, extensions))
    return out


def read_file(path):
    import _ayu_fs
    try:
        return _ayu_fs.read_bytes(path).decode("utf-8", "replace")
    except Exception:
        return None


def write_file(path, content):
    import _ayu_fs
    data = content if isinstance(content, (bytes, bytearray)) else str(content).encode("utf-8")
    _ayu_fs.write_bytes(path, data)
    return True


def delete_file(path):
    import _ayu_fs
    _ayu_fs.remove(path)
    return True


class FilesController:
    class FileInfo:
        def __init__(self, *args, **kwargs):
            self.ext = kwargs.get("ext", "")

    @staticmethod
    def register(info):
        return ""

    @staticmethod
    def unregister(ext, secret):
        pass


def get_documents_dir():
    return _base() + "/documents"
