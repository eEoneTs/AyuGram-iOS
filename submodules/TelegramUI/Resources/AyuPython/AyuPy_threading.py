import _ayu

TIMEOUT_MAX = 9223372036.0
_ident = [1]
_main = None
_active = []


def _next_ident():
    _ident[0] += 1
    return _ident[0]


class Thread:
    def __init__(self, group=None, target=None, name=None, args=(), kwargs=None, daemon=None):
        self._target = target
        self._args = tuple(args or ())
        self._kwargs = dict(kwargs or {})
        self.name = name or ("Thread-" + str(_ident[0]))
        self.daemon = bool(daemon)
        self.ident = None
        self.native_id = None
        self._started = False
        self._finished = False
        self._timer = None

    def start(self):
        if self._started:
            raise RuntimeError("threads can only be started once")
        self._started = True
        self.ident = _next_ident()
        self.native_id = self.ident
        _active.append(self)
        self._timer = _ayu.later(self._bootstrap, 0)

    def _bootstrap(self):
        if self._finished:
            return
        self._timer = None
        try:
            self.run()
        except Exception as error:
            _ayu.report(error, "thread " + str(self.name))
        finally:
            self._finished = True
            if self in _active:
                _active.remove(self)

    def run(self):
        if self._target is not None:
            self._target(*self._args, **self._kwargs)

    def join(self, timeout=None):
        if self._started and not self._finished and self._timer is not None:
            _ayu.cancel(self._timer)
            self._bootstrap()

    def is_alive(self):
        return self._started and not self._finished

    def isAlive(self):
        return self.is_alive()

    def isDaemon(self):
        return self.daemon

    def setDaemon(self, value):
        self.daemon = bool(value)

    def getName(self):
        return self.name

    def setName(self, name):
        self.name = name


class Timer(Thread):
    def __init__(self, interval, function, args=None, kwargs=None):
        super().__init__(target=function, args=args or (), kwargs=kwargs or {})
        self.interval = float(interval or 0)
        self._cancelled = False

    def start(self):
        if self._started:
            raise RuntimeError("threads can only be started once")
        self._started = True
        self.ident = _next_ident()
        self._timer = _ayu.later(self._bootstrap, int(self.interval * 1000))

    def cancel(self):
        self._cancelled = True
        if self._timer is not None:
            _ayu.cancel(self._timer)
        self._finished = True

    def run(self):
        if not self._cancelled:
            super().run()


class Lock:
    def __init__(self):
        self._locked = False

    def acquire(self, blocking=True, timeout=-1):
        self._locked = True
        return True

    def release(self):
        self._locked = False

    def locked(self):
        return self._locked

    def __enter__(self):
        self.acquire()
        return self

    def __exit__(self, *args):
        self.release()
        return False


class RLock(Lock):
    pass


def allocate_lock():
    return Lock()


class Condition:
    def __init__(self, lock=None):
        self._lock = lock or RLock()

    def acquire(self, *args):
        return self._lock.acquire()

    def release(self):
        self._lock.release()

    def wait(self, timeout=None):
        if timeout:
            _ayu.sleep(min(float(timeout), 5.0))
        return False

    def wait_for(self, predicate, timeout=None):
        return predicate()

    def notify(self, n=1):
        pass

    def notify_all(self):
        pass

    notifyAll = notify_all

    def __enter__(self):
        self.acquire()
        return self

    def __exit__(self, *args):
        self.release()
        return False


class Semaphore:
    def __init__(self, value=1):
        self._value = value

    def acquire(self, blocking=True, timeout=None):
        return True

    def release(self, n=1):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


BoundedSemaphore = Semaphore


class Event:
    def __init__(self):
        self._flag = False

    def is_set(self):
        return self._flag

    isSet = is_set

    def set(self):
        self._flag = True

    def clear(self):
        self._flag = False

    def wait(self, timeout=None):
        if self._flag:
            return True
        if timeout is None:
            return self._flag
        remaining = float(timeout)
        while remaining > 0 and not self._flag:
            step = min(remaining, 0.25)
            _ayu.sleep(step)
            remaining -= step
        return self._flag


class Barrier:
    def __init__(self, parties, action=None, timeout=None):
        self.parties = parties

    def wait(self, timeout=None):
        return 0


class local:
    pass


class _MainThread(Thread):
    def __init__(self):
        super().__init__(name="MainThread")
        self.ident = 1
        self._started = True


_main = _MainThread()


def current_thread():
    return _main


currentThread = current_thread


def main_thread():
    return _main


def get_ident():
    return 1


def get_native_id():
    return 1


def active_count():
    return len(_active) + 1


activeCount = active_count


def enumerate():
    return [_main] + list(_active)


def settrace(func):
    pass


def setprofile(func):
    pass


def stack_size(size=0):
    return 0


def excepthook(args):
    pass
