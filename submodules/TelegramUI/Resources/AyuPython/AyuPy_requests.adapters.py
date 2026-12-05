class HTTPAdapter:
    def __init__(self, *args, **kwargs):
        self.args = args

    def close(self):
        pass


class Retry:
    def __init__(self, *args, **kwargs):
        self.args = args
