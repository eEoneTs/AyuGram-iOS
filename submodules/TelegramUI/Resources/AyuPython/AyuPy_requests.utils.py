from browser import window


def quote(value, safe="/"):
    return str(window.encodeURIComponent(str(value))).replace("%2F", "/" if "/" in safe else "%2F")


def unquote(value):
    return str(window.decodeURIComponent(str(value)))


def default_user_agent(name="python-requests"):
    return name + "/2.32.0"
