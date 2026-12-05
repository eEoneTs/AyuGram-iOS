import client_utils


def parse_text(text, parse_mode="markdown", is_caption=False):
    return client_utils.parse_text(text, parse_mode, is_caption)


def parse_html(text):
    return client_utils.parse_html(text)
