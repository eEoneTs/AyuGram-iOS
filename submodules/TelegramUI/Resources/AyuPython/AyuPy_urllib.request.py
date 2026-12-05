import _ayu


class HTTPError(Exception):
    def __init__(self, url, code, msg="", hdrs=None, fp=None):
        super().__init__(str(code) + " " + str(msg))
        self.url = url
        self.code = code
        self.msg = msg
        self.hdrs = hdrs or {}
        self.headers = self.hdrs

    def read(self):
        return b""


class URLError(Exception):
    def __init__(self, reason):
        super().__init__(str(reason))
        self.reason = reason


class Request:
    def __init__(self, url, data=None, headers=None, origin_req_host=None, unverifiable=False, method=None):
        self.full_url = str(url)
        self.data = data
        self.headers = dict(headers or {})
        self.method = method

    def add_header(self, key, value):
        self.headers[key] = value

    def get_method(self):
        return self.method or ("POST" if self.data is not None else "GET")

    def get_full_url(self):
        return self.full_url


class _Response:
    def __init__(self, data, url):
        self.status = int(data.get("status") or 0)
        self.code = self.status
        self.headers = dict(data.get("headers") or {})
        self.url = str(data.get("url") or url)
        self._body64 = data.get("body64") or ""
        self._text = data.get("text")
        self._read = False

    def read(self, amount=-1):
        if self._read:
            return b""
        self._read = True
        if self._body64:
            import base64
            return base64.b64decode(self._body64)
        return str(self._text or "").encode("utf-8")

    def getcode(self):
        return self.status

    def geturl(self):
        return self.url

    def info(self):
        return self.headers

    def getheader(self, name, default=None):
        for key, value in self.headers.items():
            if key.lower() == str(name).lower():
                return value
        return default

    def close(self):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def urlopen(url, data=None, timeout=30, context=None, **kwargs):
    request = url if isinstance(url, Request) else Request(url, data)
    if data is not None and request.data is None:
        request.data = data
    payload = {"method": request.get_method(), "url": request.full_url, "headers": {str(k): str(v) for k, v in request.headers.items()}, "timeout": float(timeout or 30), "redirects": True}
    body = request.data
    if isinstance(body, bytes):
        import base64
        payload["body64"] = base64.b64encode(body).decode("ascii")
    elif isinstance(body, str):
        payload["body"] = body
    result = _ayu.http(payload)
    if result.get("error"):
        raise URLError(result.get("error"))
    response = _Response(result, request.full_url)
    if response.status >= 400:
        raise HTTPError(request.full_url, response.status, "", response.headers)
    return response


def build_opener(*handlers):
    class Opener:
        addheaders = []

        def open(self, url, data=None, timeout=30):
            return urlopen(url, data, timeout)
    return Opener()


def install_opener(opener):
    pass


def quote(value, safe="/"):
    import urllib.parse
    return urllib.parse.quote(value, safe)
