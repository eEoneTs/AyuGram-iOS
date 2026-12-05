import _ayu


class CancelledError(Exception):
    pass


class TimeoutError(Exception):
    pass


FIRST_COMPLETED = "FIRST_COMPLETED"
FIRST_EXCEPTION = "FIRST_EXCEPTION"
ALL_COMPLETED = "ALL_COMPLETED"


class Future:
    def __init__(self, fn=None, args=(), kwargs=None):
        self._fn = fn
        self._args = args
        self._kwargs = kwargs or {}
        self._done = False
        self._result = None
        self._error = None
        self._callbacks = []
        self._timer = None
        self._cancelled = False

    def _run(self):
        if self._done or self._cancelled:
            return
        self._timer = None
        try:
            if self._fn is not None:
                self._result = self._fn(*self._args, **self._kwargs)
        except Exception as error:
            self._error = error
        self._done = True
        for callback in self._callbacks:
            _ayu.guard(callback, self)
        self._callbacks = []

    def result(self, timeout=None):
        if self._cancelled:
            raise CancelledError()
        if not self._done:
            if self._timer is not None:
                _ayu.cancel(self._timer)
            self._run()
        if self._error is not None:
            raise self._error
        return self._result

    def exception(self, timeout=None):
        if not self._done:
            self.result_quiet()
        return self._error

    def result_quiet(self):
        try:
            self.result()
        except Exception:
            pass

    def done(self):
        return self._done or self._cancelled

    def running(self):
        return False

    def cancel(self):
        if self._done:
            return False
        self._cancelled = True
        if self._timer is not None:
            _ayu.cancel(self._timer)
        return True

    def cancelled(self):
        return self._cancelled

    def add_done_callback(self, fn):
        if self._done:
            _ayu.guard(fn, self)
        else:
            self._callbacks.append(fn)

    def set_result(self, value):
        self._result = value
        self._done = True

    def set_exception(self, error):
        self._error = error
        self._done = True


class Executor:
    def __init__(self, max_workers=None, thread_name_prefix="", initializer=None, initargs=()):
        self._shutdown = False
        if initializer is not None:
            _ayu.later(initializer, 0, *initargs)

    def submit(self, fn, *args, **kwargs):
        future = Future(fn, args, kwargs)
        future._timer = _ayu.later(future._run, 0)
        return future

    def map(self, fn, *iterables, timeout=None, chunksize=1):
        futures = [self.submit(fn, *args) for args in zip(*iterables)]
        return (f.result() for f in futures)

    def shutdown(self, wait=True, cancel_futures=False):
        self._shutdown = True

    def __enter__(self):
        return self

    def __exit__(self, *args):
        self.shutdown()
        return False


class ThreadPoolExecutor(Executor):
    pass


class ProcessPoolExecutor(Executor):
    pass


def as_completed(futures, timeout=None):
    for future in list(futures):
        future.result_quiet()
        yield future


def wait(futures, timeout=None, return_when=ALL_COMPLETED):
    done = set()
    for future in list(futures):
        future.result_quiet()
        done.add(future)
    return (done, set())
