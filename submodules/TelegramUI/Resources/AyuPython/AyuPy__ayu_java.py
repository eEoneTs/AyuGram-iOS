import sys
import types

ROOTS = ("java", "javax", "android", "androidx", "org", "com", "dalvik", "de", "kotlin", "kotlinx", "okhttp3", "okio")
_classes = {}
_special = {}
_NONE = frozenset(("getSuperclass", "getSuperClass", "getParent", "getParentFile", "getDeclaringClass", "getEnclosingClass", "getNextSibling", "getCause", "getOuterClass", "getComponentType", "getGenericSuperclass", "getParentFragment", "getParentLayout", "getRootView", "getNext", "next", "previous", "getPrevious"))


def _none(*args, **kwargs):
    return None
_warned = set()


def _zero(*args):
    return 0


def _same(self, other=None):
    return other if other is not None else 0


class PhantomMeta(type):
    def __str__(cls):
        return ""

    def __repr__(cls):
        return "<" + str(cls.__dict__.get("_path", cls.__name__)) + ">"

    def __getattr__(cls, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        if name in _NONE:
            return _none
        return phantom(cls.__dict__.get("_path", cls.__name__) + "." + name)

    def __bool__(cls):
        return False

    def __len__(cls):
        return 0

    def __iter__(cls):
        return iter(())

    def __int__(cls):
        return 0

    def __index__(cls):
        return 0

    def __float__(cls):
        return 0.0

    def __lt__(cls, other):
        return False

    def __le__(cls, other):
        return False

    def __gt__(cls, other):
        return False

    def __ge__(cls, other):
        return False

    def __or__(cls, other):
        return other

    def __ror__(cls, other):
        return other

    def __and__(cls, other):
        return 0

    def __rand__(cls, other):
        return 0

    def __add__(cls, other):
        return other

    def __radd__(cls, other):
        return other

    def __sub__(cls, other):
        return 0

    def __rsub__(cls, other):
        return other

    def __mul__(cls, other):
        return 0

    def __rmul__(cls, other):
        return 0

    def __neg__(cls):
        return 0

    def __getitem__(cls, key):
        return phantom(cls.__dict__.get("_path", cls.__name__) + "[]")

    def __fspath__(cls):
        return "/tmp/" + str(cls.__dict__.get("_path", cls.__name__)).rsplit(".", 1)[-1]


class Phantom(metaclass=PhantomMeta):
    _path = "java"

    def __init__(self, *args, **kwargs):
        pass

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        if name in _NONE:
            return _none
        return phantom(type(self).__dict__.get("_path", "java") + "." + name)

    def __call__(self, *args, **kwargs):
        return phantom(type(self).__dict__.get("_path", "java") + "()")()

    def __bool__(self):
        return False

    def __len__(self):
        return 0

    def __iter__(self):
        return iter(())

    def __contains__(self, item):
        return False

    def __getitem__(self, key):
        return phantom(type(self).__dict__.get("_path", "java") + "[]")()

    def __setitem__(self, key, value):
        pass

    def __int__(self):
        return 0

    def __index__(self):
        return 0

    def __float__(self):
        return 0.0

    def __str__(self):
        return ""

    def __repr__(self):
        return "<" + type(self).__dict__.get("_path", "java") + ">"

    def __eq__(self, other):
        return self is other

    def __ne__(self, other):
        return self is not other

    def __hash__(self):
        return id(self)

    def __lt__(self, other):
        return False

    def __le__(self, other):
        return False

    def __gt__(self, other):
        return False

    def __ge__(self, other):
        return False

    def __add__(self, other):
        return other

    def __radd__(self, other):
        return other

    def __sub__(self, other):
        return 0

    def __rsub__(self, other):
        return other

    def __mul__(self, other):
        return 0

    def __rmul__(self, other):
        return 0

    def __truediv__(self, other):
        return 0

    def __floordiv__(self, other):
        return 0

    def __mod__(self, other):
        return 0

    def __or__(self, other):
        return other

    def __ror__(self, other):
        return other

    def __and__(self, other):
        return 0

    def __rand__(self, other):
        return 0

    def __neg__(self):
        return 0

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def __fspath__(self):
        return "/tmp/" + type(self).__dict__.get("_path", "java").rsplit(".", 1)[-1]


def phantom(path):
    if path in _special:
        return _special[path]
    cls = _classes.get(path)
    if cls is None:
        short = path.rsplit(".", 1)[-1] or "Java"
        cls = PhantomMeta(short.replace("(", "").replace(")", "").replace("[", "").replace("]", "") or "Java", (Phantom,), {"_path": path})
        _classes[path] = cls
    return cls


def special(path):
    def register(value):
        _special[path] = value
        return value
    return register


class JavaModule(types.ModuleType):
    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        full = self.__name__ + "." + name
        if full in sys.modules:
            return sys.modules[full]
        return phantom(full)


def _module(name):
    if name in sys.modules:
        return sys.modules[name]
    parts = name.split(".")
    for i in range(1, len(parts) + 1):
        sub = ".".join(parts[:i])
        if sub not in sys.modules:
            module = JavaModule(sub)
            module.__path__ = []
            module.__package__ = sub
            sys.modules[sub] = module
            if i > 1:
                setattr(sys.modules[".".join(parts[:i - 1])], parts[i - 1], module)
    return sys.modules[name]


def _set(path, value):
    module_name, attr = path.rsplit(".", 1)
    setattr(_module(module_name), attr, value)
    _special[path] = value


def jclass(name):
    return phantom(str(name).replace("$", "."))


def dynamic_proxy(*interfaces):
    class Proxy(object):
        def __init__(self, *args, **kwargs):
            pass

        def __getattr__(self, name):
            if name.startswith("__") and name.endswith("__"):
                raise AttributeError(name)
            return phantom("proxy." + name)
    return Proxy


def static_proxy(*args, **kwargs):
    return dynamic_proxy()


def jarray(element_type):
    def make(values=None, *args):
        if values is None:
            return []
        if isinstance(values, int):
            return [0] * values
        return list(values)
    return make


def cast(cls, obj):
    return obj


class ArrayList(list):
    def __init__(self, values=None, *args):
        if values is None or isinstance(values, int) or isinstance(values, Phantom):
            super().__init__()
        else:
            super().__init__(values)

    def add(self, *args):
        if len(args) == 2:
            self.insert(int(args[0]), args[1])
        elif args:
            self.append(args[0])
        return True

    def addAll(self, values):
        self.extend(list(values or []))
        return True

    def get(self, index):
        return self[int(index)]

    def set(self, index, value):
        old = self[int(index)]
        self[int(index)] = value
        return old

    def size(self):
        return len(self)

    def isEmpty(self):
        return len(self) == 0

    def contains(self, value):
        return value in self

    def indexOf(self, value):
        return self.index(value) if value in self else -1

    def clear(self):
        del self[:]

    def remove(self, value):
        if isinstance(value, int) and not isinstance(value, bool) and 0 <= value < len(self):
            return self.pop(value)
        if value in self:
            list.remove(self, value)
            return True
        return False

    def toArray(self, *args):
        return list(self)

    def iterator(self):
        return _Iterator(self)

    def stream(self):
        return phantom("java.util.stream.Stream")()


class _Iterator:
    def __init__(self, values):
        self.values = list(values)
        self.index = 0

    def hasNext(self):
        return self.index < len(self.values)

    def next(self):
        value = self.values[self.index]
        self.index += 1
        return value


class HashMap(dict):
    def __init__(self, values=None, *args):
        if isinstance(values, dict):
            super().__init__(values)
        else:
            super().__init__()

    def put(self, key, value):
        old = dict.get(self, key)
        self[key] = value
        return old

    def get(self, key, default=None):
        return dict.get(self, key, default)

    def getOrDefault(self, key, default):
        return dict.get(self, key, default)

    def containsKey(self, key):
        return key in self

    def containsValue(self, value):
        return value in self.values()

    def remove(self, key):
        return self.pop(key, None)

    def size(self):
        return len(self)

    def isEmpty(self):
        return len(self) == 0

    def keySet(self):
        return ArrayList(list(self.keys()))

    def entrySet(self):
        return ArrayList([_Entry(k, v) for k, v in self.items()])

    def putAll(self, values):
        self.update(dict(values or {}))


class _Entry:
    def __init__(self, key, value):
        self.key = key
        self.value = value

    def getKey(self):
        return self.key

    def getValue(self):
        return self.value


class _Locale:
    def __init__(self, language=None, *args):
        self.language = language

    def getLanguage(self):
        if self.language:
            return self.language
        import _ayu
        return _ayu.state["language"]

    def getCountry(self):
        return ""

    def toString(self):
        return self.getLanguage()

    def __str__(self):
        return self.getLanguage()


class Locale(_Locale):
    ENGLISH = _Locale("en")
    US = _Locale("en")
    ROOT = _Locale("en")

    @staticmethod
    def getDefault(*args):
        return _Locale()

    @staticmethod
    def forLanguageTag(tag):
        return _Locale(str(tag).split("-")[0])


def _run_callable(value):
    if value is None:
        return
    run = getattr(value, "run", None)
    if callable(run) and not isinstance(run, PhantomMeta):
        run()
    elif callable(value) and not isinstance(value, (Phantom, PhantomMeta)):
        value()


class AndroidUtilities(Phantom):
    _path = "org.telegram.messenger.AndroidUtilities"
    density = 3.0

    @staticmethod
    def runOnUIThread(runnable, delay=0):
        import _ayu
        _ayu.later(_run_callable, int(delay or 0), runnable)

    @staticmethod
    def cancelRunOnUIThread(runnable):
        pass

    @staticmethod
    def dp(value):
        try:
            return int(round(float(value) * 3))
        except Exception:
            return 0

    @staticmethod
    def dpf2(value):
        try:
            return float(value) * 3
        except Exception:
            return 0.0

    @staticmethod
    def addToClipboard(text):
        import _ayu
        _ayu.call_quiet("system.clipboardSet", str(text))
        return True

    @staticmethod
    def isTablet():
        return False

    @staticmethod
    def getStringFromClipboard(*args):
        import _ayu
        return _ayu.call_quiet("system.clipboardGet") or ""


class _UserConfigInstance:
    def __init__(self, account=0):
        self.account = account

    def getClientUserId(self):
        import _ayu
        return _ayu.state["me"]

    def isClientActivated(self):
        return True

    def getCurrentUser(self):
        user = phantom("org.telegram.tgnet.TLRPC.User")()
        import _ayu
        user.id = _ayu.state["me"]
        return user

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return phantom("org.telegram.messenger.UserConfig." + name)


class UserConfig(Phantom):
    _path = "org.telegram.messenger.UserConfig"
    selectedAccount = 0
    MAX_ACCOUNT_COUNT = 1

    @staticmethod
    def getInstance(account=0):
        return _UserConfigInstance(account)

    @staticmethod
    def isValidAccount(account):
        return account == 0


class _LocaleInstance:
    def getCurrentLocale(self):
        return _Locale()

    def getSystemDefaultLocale(self):
        return _Locale()

    def getLanguageOverride(self):
        return None

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return phantom("org.telegram.messenger.LocaleController." + name)


class LocaleController(Phantom):
    _path = "org.telegram.messenger.LocaleController"
    isRTL = False

    @staticmethod
    def getInstance(*args):
        return _LocaleInstance()

    @staticmethod
    def getString(*args):
        for value in args:
            if isinstance(value, str):
                return value
        return ""

    @staticmethod
    def formatString(*args):
        for value in args:
            if isinstance(value, str):
                return value
        return ""

    @staticmethod
    def getCurrentLanguageName():
        import _ayu
        return _ayu.state["language"]

    @staticmethod
    def getCurrentLanguageShortName():
        import _ayu
        return _ayu.state["language"]


class _Boxed(Phantom):
    _path = "java.lang.Number"
    MAX_VALUE = 2147483647
    MIN_VALUE = -2147483648

    @staticmethod
    def valueOf(value):
        try:
            return int(value)
        except Exception:
            return 0

    @staticmethod
    def parseInt(value, *args):
        return int(str(value), int(args[0]) if args else 10)

    @staticmethod
    def parseLong(value, *args):
        return int(str(value), int(args[0]) if args else 10)

    @staticmethod
    def toString(value, *args):
        return str(value)


class _Bool(Phantom):
    _path = "java.lang.Boolean"
    TRUE = True
    FALSE = False

    @staticmethod
    def valueOf(value):
        return bool(value) if not isinstance(value, str) else value.lower() == "true"

    @staticmethod
    def parseBoolean(value):
        return str(value).lower() == "true"


class _System(Phantom):
    _path = "java.lang.System"

    @staticmethod
    def currentTimeMillis():
        import time
        return int(time.time() * 1000)

    @staticmethod
    def nanoTime():
        import time
        return int(time.time() * 1000000000)

    @staticmethod
    def getProperty(*args):
        return None


class _JString(Phantom):
    _path = "java.lang.String"

    @staticmethod
    def valueOf(value):
        return str(value)

    @staticmethod
    def format(fmt, *args):
        try:
            return str(fmt).replace("%d", "%s") % args
        except Exception:
            return str(fmt)


class _Build(Phantom):
    _path = "android.os.Build"
    MANUFACTURER = "Apple"
    MODEL = "iPhone"
    BRAND = "Apple"
    DEVICE = "iPhone"


class _BuildVersion(Phantom):
    _path = "android.os.Build.VERSION"
    SDK_INT = 34
    RELEASE = "14"


class _BuildCodes(Phantom):
    _path = "android.os.Build.VERSION_CODES"
    O = 26
    P = 28
    Q = 29
    R = 30
    S = 31
    TIRAMISU = 33
    UPSIDE_DOWN_CAKE = 34


def _jint(value=0):
    try:
        return int(value)
    except Exception:
        return 0


def _jfloat(value=0.0):
    try:
        return float(value)
    except Exception:
        return 0.0


def _jbool(value=False):
    return bool(value)


def prepare(source):
    for raw in str(source).split("\n"):
        for statement in raw.split(";"):
            line = statement.strip()
            names = []
            if line.startswith("from "):
                parts = line.split()
                if len(parts) >= 2:
                    names.append(parts[1])
            elif line.startswith("import "):
                for chunk in line[7:].split(","):
                    chunk = chunk.strip().split(" as ")[0].strip()
                    if chunk:
                        names.append(chunk)
            for name in names:
                if name.split(".")[0] in ROOTS:
                    _module(name)


def install():
    java = _module("java")
    java.jclass = jclass
    java.dynamic_proxy = dynamic_proxy
    java.static_proxy = static_proxy
    java.jarray = jarray
    java.cast = cast
    java.jint = _jint
    java.jlong = _jint
    java.jshort = _jint
    java.jbyte = _jint
    java.jchar = lambda value="": str(value)
    java.jfloat = _jfloat
    java.jdouble = _jfloat
    java.jboolean = _jbool
    java.jvoid = None
    java.detach = lambda *args: None
    java.chaquopy = phantom("java.chaquopy")
    _set("java.util.ArrayList", ArrayList)
    _set("java.util.List", ArrayList)
    _set("java.util.LinkedList", ArrayList)
    _set("java.util.HashMap", HashMap)
    _set("java.util.Map", HashMap)
    _set("java.util.LinkedHashMap", HashMap)
    _set("java.util.HashSet", ArrayList)
    _set("java.util.Locale", Locale)
    _set("java.lang.Integer", _Boxed)
    _set("java.lang.Long", _Boxed)
    _set("java.lang.Short", _Boxed)
    _set("java.lang.Byte", _Boxed)
    _set("java.lang.Float", _Boxed)
    _set("java.lang.Double", _Boxed)
    _set("java.lang.Boolean", _Bool)
    _set("java.lang.System", _System)
    _set("java.lang.String", _JString)
    _set("java.lang.Object", object)
    _set("java.lang.Runnable", phantom("java.lang.Runnable"))
    _set("android.os.Build", _Build)
    _Build.VERSION = _BuildVersion
    _Build.VERSION_CODES = _BuildCodes
    _set("org.telegram.messenger.AndroidUtilities", AndroidUtilities)
    _set("org.telegram.messenger.UserConfig", UserConfig)
    _set("org.telegram.messenger.LocaleController", LocaleController)
