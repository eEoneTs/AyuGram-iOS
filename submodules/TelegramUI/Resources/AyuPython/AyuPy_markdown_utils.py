from enum import Enum


class TLEntityType(Enum):
    CODE = "code"
    PRE = "pre"
    STRIKETHROUGH = "strikethrough"
    TEXT_LINK = "text_link"
    BOLD = "bold"
    ITALIC = "italic"
    UNDERLINE = "underline"
    SPOILER = "spoiler"
    CUSTOM_EMOJI = "custom_emoji"
    BLOCKQUOTE = "blockquote"


class RawEntity:
    def __init__(self, type, offset, length, language=None, url=None, document_id=None):
        self.type = type
        self.offset = offset
        self.length = length
        self.language = language
        self.url = url
        self.document_id = document_id

    def to_tlrpc_object(self):
        return self

    def to_dict(self):
        kind = getattr(self.type, "value", self.type)
        out = {"type": str(kind), "offset": int(self.offset), "length": int(self.length)}
        if self.url:
            out["url"] = str(self.url)
        if self.language:
            out["language"] = str(self.language)
        if self.document_id:
            out["documentId"] = str(self.document_id)
        return out


class ParsedMessage:
    def __init__(self, text, entities):
        self.text = text
        self.entities = tuple(entities)


def to_utf16_len(s):
    count = 0
    for ch in s:
        count += 2 if ord(ch) > 0xFFFF else 1
    return count


_MARKS = [("```", TLEntityType.PRE), ("**", TLEntityType.BOLD), ("__", TLEntityType.UNDERLINE), ("~~", TLEntityType.STRIKETHROUGH), ("||", TLEntityType.SPOILER), ("`", TLEntityType.CODE), ("*", TLEntityType.ITALIC), ("_", TLEntityType.ITALIC)]


def count_chars_until(string, stop_chars, start_index=0):
    index = start_index
    while index < len(string) and string[index] not in stop_chars:
        index += 1
    return index - start_index


def _parse(text, base, entities):
    out = ""
    i = 0
    while i < len(text):
        if text[i] == "\\" and i + 1 < len(text):
            out += text[i + 1]
            i += 2
            continue
        if text[i] == "[":
            close = text.find("](", i)
            end = text.find(")", close + 2) if close != -1 else -1
            if close != -1 and end != -1:
                label = text[i + 1:close]
                url = text[close + 2:end]
                start = base + to_utf16_len(out)
                inner = _parse(label, start, entities)
                if url.startswith("tg://emoji?id="):
                    entities.append(RawEntity(TLEntityType.CUSTOM_EMOJI, start, to_utf16_len(inner), document_id=url.split("=", 1)[1]))
                else:
                    entities.append(RawEntity(TLEntityType.TEXT_LINK, start, to_utf16_len(inner), url=url))
                out += inner
                i = end + 1
                continue
        matched = False
        for mark, kind in _MARKS:
            if text.startswith(mark, i):
                close = text.find(mark, i + len(mark))
                if close > i + len(mark) - 1 and close != -1 and close > i + len(mark):
                    inner_raw = text[i + len(mark):close]
                    start = base + to_utf16_len(out)
                    if kind == TLEntityType.PRE:
                        language = None
                        if "\n" in inner_raw:
                            first, rest = inner_raw.split("\n", 1)
                            if first.strip() and " " not in first.strip():
                                language = first.strip()
                                inner_raw = rest
                        inner = inner_raw
                        entities.append(RawEntity(kind, start, to_utf16_len(inner), language=language))
                    elif kind == TLEntityType.CODE:
                        inner = inner_raw
                        entities.append(RawEntity(kind, start, to_utf16_len(inner)))
                    else:
                        inner = _parse(inner_raw, start, entities)
                        entities.append(RawEntity(kind, start, to_utf16_len(inner)))
                    out += inner
                    i = close + len(mark)
                    matched = True
                    break
        if matched:
            continue
        out += text[i]
        i += 1
    return out


def parse_markdown(markdown):
    entities = []
    text = _parse(str(markdown or ""), 0, entities)
    entities.sort(key=lambda e: (e.offset, -e.length))
    return ParsedMessage(text, entities)
