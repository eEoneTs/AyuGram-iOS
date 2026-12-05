import _ayu
from browser import window
import javascript


from requests.exceptions import RequestException, HTTPError, ConnectionError, Timeout, ReadTimeout, ConnectTimeout, TooManyRedirects, JSONDecodeError, InvalidURL, MissingSchema, SSLError, ChunkedEncodingError
import requests.exceptions as exceptions
import requests.adapters as adapters


class _Headers(dict):
    def __init__(self, values=None):
        super().__init__()
        for key, value in dict(values or {}).items():
            self[str(key).lower()] = value

    def __getitem__(self, key):
        return dict.__getitem__(self, str(key).lower())

    def get(self, key, default=None):
        return dict.get(self, str(key).lower(), default)

    def __contains__(self, key):
        return dict.__contains__(self, str(key).lower())


class Response:
    def __init__(self, data, url, method):
        self.status_code = int(data.get("status") or 0)
        self.headers = _Headers(data.get("headers") or {})
        self.url = str(data.get("url") or url)
        self._body64 = data.get("body64") or ""
        self._text = data.get("text")
        self._content = None
        self.encoding = "utf-8"
        self.reason = str(data.get("reason") or "")
        self.ok = 200 <= self.status_code < 400
        self.request = None
        self.elapsed = None
        self.history = []
        self.cookies = {}
        self.method = method

    @property
    def content(self):
        if self._content is None:
            if self._body64:
                import base64
                self._content = base64.b64decode(self._body64)
            elif self._text is not None:
                self._content = str(self._text).encode("utf-8")
            else:
                self._content = b""
        return self._content

    @property
    def text(self):
        if self._text is not None:
            return str(self._text)
        return self.content.decode("utf-8", "replace")

    def json(self, **kwargs):
        try:
            return javascript.JSON.parse(self.text)
        except Exception as error:
            raise JSONDecodeError(str(error), response=self)

    def raise_for_status(self):
        if self.status_code >= 400:
            raise HTTPError(str(self.status_code) + " Error for url: " + self.url, response=self)

    def iter_content(self, chunk_size=1, decode_unicode=False):
        data = self.content
        size = max(1, int(chunk_size or 1))
        for i in range(0, len(data), size):
            yield data[i:i + size]

    def iter_lines(self, chunk_size=512, decode_unicode=False, delimiter=None):
        for line in self.text.split(delimiter or "\n"):
            yield line if decode_unicode else line.encode("utf-8")

    def close(self):
        pass

    def __bool__(self):
        return self.ok

    def __repr__(self):
        return "<Response [" + str(self.status_code) + "]>"

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def _quote(value):
    return str(window.encodeURIComponent(str(value)))


def _encode(values):
    if values is None:
        return ""
    if isinstance(values, str):
        return values
    if isinstance(values, bytes):
        return values.decode("utf-8", "replace")
    pairs = values.items() if isinstance(values, dict) else list(values)
    out = []
    for key, value in pairs:
        if value is None:
            continue
        if isinstance(value, (list, tuple)):
            for item in value:
                out.append(_quote(key) + "=" + _quote(item))
        else:
            out.append(_quote(key) + "=" + _quote(value))
    return "&".join(out)


def request(method, url, params=None, data=None, json=None, headers=None, cookies=None, files=None, auth=None, timeout=None, allow_redirects=True, proxies=None, verify=True, stream=False, cert=None):
    url = str(url)
    query = _encode(params)
    if query:
        url += ("&" if "?" in url else "?") + query
    out_headers = {}
    for key, value in dict(headers or {}).items():
        out_headers[str(key)] = str(value)
    body = None
    body64 = None
    if json is not None:
        body = _ayu.to_json(json)
        if not any(k.lower() == "content-type" for k in out_headers):
            out_headers["Content-Type"] = "application/json"
    elif isinstance(data, bytes):
        import base64
        body64 = base64.b64encode(data).decode("ascii")
    elif isinstance(data, str):
        body = data
    elif data is not None:
        body = _encode(data)
        if not any(k.lower() == "content-type" for k in out_headers):
            out_headers["Content-Type"] = "application/x-www-form-urlencoded"
    if files:
        raise RequestException("file uploads are not supported on iOS")
    if auth is not None and isinstance(auth, (tuple, list)) and len(auth) == 2:
        import base64
        out_headers["Authorization"] = "Basic " + base64.b64encode((str(auth[0]) + ":" + str(auth[1])).encode("utf-8")).decode("ascii")
    seconds = timeout
    if isinstance(timeout, (tuple, list)):
        seconds = max([float(t or 0) for t in timeout] or [30])
    payload = {"method": str(method).upper(), "url": url, "headers": out_headers, "timeout": float(seconds or 30), "redirects": bool(allow_redirects)}
    if body is not None:
        payload["body"] = body
    if body64 is not None:
        payload["body64"] = body64
    result = _ayu.http(payload)
    if result.get("error"):
        message = str(result.get("error"))
        if "timed out" in message.lower():
            raise Timeout(message)
        raise ConnectionError(message)
    return Response(result, url, payload["method"])


def get(url, params=None, **kwargs):
    return request("GET", url, params=params, **kwargs)


def post(url, data=None, json=None, **kwargs):
    return request("POST", url, data=data, json=json, **kwargs)


def put(url, data=None, **kwargs):
    return request("PUT", url, data=data, **kwargs)


def patch(url, data=None, **kwargs):
    return request("PATCH", url, data=data, **kwargs)


def delete(url, **kwargs):
    return request("DELETE", url, **kwargs)


def head(url, **kwargs):
    return request("HEAD", url, **kwargs)


def options(url, **kwargs):
    return request("OPTIONS", url, **kwargs)


class Session:
    def __init__(self):
        self.headers = {}
        self.params = {}
        self.cookies = {}
        self.auth = None
        self.verify = True
        self.proxies = {}

    def request(self, method, url, **kwargs):
        headers = dict(self.headers)
        headers.update(kwargs.pop("headers", None) or {})
        params = dict(self.params)
        params.update(kwargs.pop("params", None) or {})
        if self.auth is not None and "auth" not in kwargs:
            kwargs["auth"] = self.auth
        return request(method, url, params=params or None, headers=headers, **kwargs)

    def get(self, url, **kwargs):
        return self.request("GET", url, **kwargs)

    def post(self, url, data=None, json=None, **kwargs):
        return self.request("POST", url, data=data, json=json, **kwargs)

    def put(self, url, **kwargs):
        return self.request("PUT", url, **kwargs)

    def patch(self, url, **kwargs):
        return self.request("PATCH", url, **kwargs)

    def delete(self, url, **kwargs):
        return self.request("DELETE", url, **kwargs)

    def head(self, url, **kwargs):
        return self.request("HEAD", url, **kwargs)

    def mount(self, *args):
        pass

    def close(self):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def session():
    return Session()


class _Codes:
    ok = 200
    created = 201
    no_content = 204
    bad_request = 400
    unauthorized = 401
    forbidden = 403
    not_found = 404
    too_many_requests = 429
    server_error = 500


codes = _Codes
__version__ = "2.32.0"
