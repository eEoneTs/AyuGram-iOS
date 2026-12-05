import _ayu
import _ayu_java

PLUGINS_QUEUE = "pluginsQueue"
GLOBAL_QUEUE = "globalQueue"
STAGE_QUEUE = "stageQueue"
UI_QUEUE = "uiQueue"
EXTERNAL_NETWORK_QUEUE = "externalNetworkQueue"
_warned = set()


def _warn(what):
    if what not in _warned:
        _warned.add(what)
        _ayu.log("warn", what + " works only on Android and is skipped on iOS")


def get_selected_account():
    return 0


def get_hook_account():
    return 0


class _Scope:
    def __init__(self, account):
        self.account = account

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def account_scope(account):
    return _Scope(account)


def get_queue_by_name(queue_name):
    return _ayu_java.phantom("org.telegram.messenger.DispatchQueue")()


def run_on_queue(fn, queue_name=PLUGINS_QUEUE, delay=0):
    _ayu.later(fn, int(delay or 0))


class RequestCallback:
    def __init__(self, fn, account=None):
        self.fn = fn

    def run(self, response=None, error=None):
        _ayu.guard(self.fn, response, error)


def send_request(request, fn, account=None):
    _warn("send_request")
    return 0


def get_last_fragment():
    return _ayu_java.phantom("org.telegram.ui.ActionBar.BaseFragment")()


def get_account_instance(account=None):
    return _ayu_java.phantom("org.telegram.messenger.AccountInstance")()


def get_messages_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.MessagesController")()


def get_contacts_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.ContactsController")()


def get_media_data_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.MediaDataController")()


def get_connections_manager(account=None):
    return _ayu_java.phantom("org.telegram.tgnet.ConnectionsManager")()


def get_location_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.LocationController")()


def get_notifications_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.NotificationsController")()


def get_messages_storage(account=None):
    return _ayu_java.phantom("org.telegram.messenger.MessagesStorage")()


def get_send_messages_helper(account=None):
    return _ayu_java.phantom("org.telegram.messenger.SendMessagesHelper")()


def get_file_loader(account=None):
    return _ayu_java.phantom("org.telegram.messenger.FileLoader")()


def get_secret_chat_helper(account=None):
    return _ayu_java.phantom("org.telegram.messenger.SecretChatHelper")()


def get_download_controller(account=None):
    return _ayu_java.phantom("org.telegram.messenger.DownloadController")()


def get_notifications_settings(account=None):
    return _ayu_java.phantom("android.content.SharedPreferences")()


def get_notification_center(account=None):
    return _ayu_java.phantom("org.telegram.messenger.NotificationCenter")()


def get_media_controller():
    return _ayu_java.phantom("org.telegram.messenger.MediaController")()


def get_user_config(account=None):
    return _ayu_java.UserConfig.getInstance(account or 0)


class _Peer:
    def __init__(self, dialog_id):
        dialog_id = int(dialog_id or 0)
        self.user_id = dialog_id if dialog_id > 0 else 0
        self.chat_id = -dialog_id if dialog_id < 0 else 0
        self.channel_id = -dialog_id if dialog_id < 0 else 0


class _Owner:
    def __init__(self, data):
        self.message = str(data.get("text") or "")
        self.id = int(data.get("messageId") or data.get("id") or 0)
        self.date = int(data.get("date") or 0)
        self.out = bool(data.get("isOutgoing"))
        self.dialog_id = int(data.get("dialogId") or 0)
        self.peer_id = _Peer(self.dialog_id)
        self.from_id = _Peer(int(data.get("authorDialogId") or (_ayu.state["me"] if self.out else self.dialog_id)))
        self.entities = _ayu_java.ArrayList()
        self.media = None
        self.reply_to = None
        self.flags = 0

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return None


class MessageObject:
    def __init__(self, data):
        self.messageOwner = _Owner(data)
        self.messageText = self.messageOwner.message
        self.caption = None
        self.type = 0
        self.currentAccount = 0

    def getId(self):
        return self.messageOwner.id

    def getDialogId(self):
        return self.messageOwner.dialog_id

    def isOut(self):
        return self.messageOwner.out

    def isOutOwner(self):
        return self.messageOwner.out

    def getFromChatId(self):
        return self.messageOwner.from_id.user_id or -self.messageOwner.from_id.chat_id

    def getSenderId(self):
        return self.getFromChatId()

    def getChatId(self):
        return self.messageOwner.peer_id.chat_id

    def isSent(self):
        return True

    def getText(self):
        return self.messageText

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return _ayu_java.phantom("org.telegram.messenger.MessageObject." + name)


class SendMessageParams:
    def __init__(self, data):
        self.peer = int(data.get("dialogId") or 0)
        self.message = str(data.get("text") or "")
        self.caption = None
        self.entities = None
        reply = data.get("replyToMessageId")
        self.replyToMsg = MessageObject({"messageId": reply, "dialogId": self.peer}) if reply else None
        self.replyToTopMsg = None
        self.notify = True
        self.scheduleDate = 0
        self.photo = None
        self.document = None
        self.location = None
        self.poll = None
        self.webPage = None
        self.searchLinks = True
        self.replyQuote = None
        self.params = None

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return None


def _send_params(data):
    return SendMessageParams(data)


def _menu_context(data):
    dialog_id = int(data.get("dialogId") or 0)
    context = {"account": 0, "dialog_id": dialog_id, "context": _ayu_java.phantom("android.content.Context")(), "fragment": get_last_fragment()}
    if dialog_id > 0:
        context["userId"] = dialog_id
        user = _ayu_java.phantom("org.telegram.tgnet.TLRPC.User")()
        user.id = dialog_id
        context["user"] = user
    elif dialog_id < 0:
        context["chatId"] = -dialog_id
        chat = _ayu_java.phantom("org.telegram.tgnet.TLRPC.Chat")()
        chat.id = -dialog_id
        context["chat"] = chat
    if data.get("messageId"):
        context["message"] = MessageObject(data)
        context["text"] = str(data.get("text") or "")
        context["message_id"] = int(data.get("messageId") or 0)
    return context


class _Update:
    def __init__(self, data):
        self.message = MessageObject(data).messageOwner
        self.pts = 0
        self.pts_count = 0

    def __getattr__(self, name):
        if name.startswith("__") and name.endswith("__"):
            raise AttributeError(name)
        return None


def _make_update(data):
    return _Update(data)


_ENTITY_NAMES = {
    "bold": "bold", "italic": "italic", "underline": "underline", "strike": "strikethrough", "strikethrough": "strikethrough",
    "code": "code", "pre": "pre", "texturl": "text_link", "text_link": "text_link", "spoiler": "spoiler",
    "customemoji": "custom_emoji", "custom_emoji": "custom_emoji", "blockquote": "blockquote", "url": "url", "mention": "mention",
    "hashtag": "hashtag", "email": "email", "phone": "phone",
}


def _entity_kind(entity):
    kind = getattr(entity, "type", None)
    if kind is not None and not isinstance(kind, (_ayu_java.Phantom, _ayu_java.PhantomMeta)):
        return str(getattr(kind, "value", kind)).lower()
    path = type(entity).__dict__.get("_path", type(entity).__name__)
    name = path.rsplit(".", 1)[-1].replace("TL_messageEntity", "").replace("TL_inputMessageEntity", "").lower()
    if "mentionname" in name:
        return "mention_name"
    return _ENTITY_NAMES.get(name, name)


def _entities_out(entities):
    if entities is None or isinstance(entities, (_ayu_java.Phantom, _ayu_java.PhantomMeta)):
        return None
    out = []
    try:
        values = list(entities)
    except Exception:
        return None
    for entity in values:
        if hasattr(entity, "to_dict"):
            out.append(entity.to_dict())
            continue
        kind = _entity_kind(entity)
        try:
            item = {"type": kind, "offset": int(getattr(entity, "offset", 0) or 0), "length": int(getattr(entity, "length", 0) or 0)}
        except Exception:
            continue
        url = getattr(entity, "url", None)
        if isinstance(url, str) and url:
            item["url"] = url
        language = getattr(entity, "language", None)
        if isinstance(language, str) and language:
            item["language"] = language
        document = getattr(entity, "document_id", None)
        if isinstance(document, int) and document:
            item["documentId"] = str(document)
        user = getattr(entity, "user_id", None)
        if isinstance(user, int) and user:
            item["userId"] = str(user)
        if item["length"] > 0:
            out.append(item)
    return out


def _html_unescape(text):
    return text.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'").replace("&amp;", "&")


def parse_html(source):
    import markdown_utils
    text = ""
    entities = []
    stack = []
    i = 0
    tags = {"b": "bold", "strong": "bold", "i": "italic", "em": "italic", "u": "underline", "ins": "underline", "s": "strikethrough", "strike": "strikethrough", "del": "strikethrough", "code": "code", "pre": "pre", "a": "text_link", "tg-spoiler": "spoiler", "blockquote": "blockquote", "tg-emoji": "custom_emoji"}
    source = str(source or "")
    while i < len(source):
        if source[i] == "<":
            end = source.find(">", i)
            if end != -1:
                raw = source[i + 1:end].strip()
                closing = raw.startswith("/")
                body = raw[1:] if closing else raw
                name = body.split(" ")[0].lower()
                attrs = body[len(name):]
                if name == "span" and "tg-spoiler" in attrs:
                    name = "tg-spoiler"
                if name == "br":
                    text += "\n"
                    i = end + 1
                    continue
                if name in tags or name == "span":
                    if closing:
                        for index in range(len(stack) - 1, -1, -1):
                            if stack[index][0] == name:
                                tag, start, extra = stack.pop(index)
                                length = markdown_utils.to_utf16_len(text) - start
                                if tag in tags and length > 0:
                                    entity = {"type": tags[tag], "offset": start, "length": length}
                                    entity.update(extra)
                                    entities.append(entity)
                                break
                    else:
                        extra = {}
                        for key, field in (("href", "url"), ("emoji-id", "documentId"), ("class", "language")):
                            marker = key + "="
                            at = attrs.find(marker)
                            if at != -1:
                                rest = attrs[at + len(marker):].strip()
                                if rest[:1] in ("\"", "'"):
                                    quote = rest[0]
                                    value = rest[1:].split(quote, 1)[0]
                                else:
                                    value = rest.split(" ")[0]
                                if field == "language":
                                    value = value.replace("language-", "")
                                extra[field] = _html_unescape(value)
                        stack.append((name, markdown_utils.to_utf16_len(text), extra))
                    i = end + 1
                    continue
        if source[i] == "&":
            end = source.find(";", i)
            if end != -1 and end - i <= 8:
                text += _html_unescape(source[i:end + 1])
                i = end + 1
                continue
        text += source[i]
        i += 1
    return text, entities


def parse_text(text, parse_mode, is_caption=False):
    mode = str(parse_mode or "").lower()
    if mode == "html":
        value, entities = parse_html(text)
    else:
        import markdown_utils
        parsed = markdown_utils.parse_markdown(text)
        value = parsed.text
        entities = [e.to_dict() for e in parsed.entities]
    if is_caption:
        return {"caption": value, "entities": entities}
    return {"message": value, "entities": entities}


def send_message(params, parse_mode=None, account=None):
    params = dict(params or {})
    if parse_mode:
        source = params.get("message") if params.get("message") else params.get("caption")
        if source:
            parsed = parse_text(source, parse_mode, not params.get("message"))
            params.update(parsed)
    text = params.get("message")
    if not text:
        text = params.get("caption")
    if params.get("photo") or params.get("document") or params.get("poll") or params.get("location"):
        _warn("sending media from plugins")
        if not text:
            return None
    if not text:
        return None
    reply = params.get("replyToMsg")
    reply_id = 0
    if reply is not None:
        try:
            reply_id = int(reply.getId())
        except Exception:
            reply_id = int(getattr(getattr(reply, "messageOwner", None), "id", 0) or 0)
    options = {"silent": not params.get("notify", True), "replyTo": reply_id}
    entities = params.get("entities")
    converted = entities if isinstance(entities, list) and all(isinstance(e, dict) for e in entities) else _entities_out(entities)
    if converted:
        options["entities"] = converted
    _ayu.call_async("messages.sendDialog", [str(int(params.get("peer") or 0)), str(text), options], None)
    return None


def send_text(peer, text, account=None, parse_mode=None, **kwargs):
    params = {"peer": peer, "message": text}
    params.update(kwargs)
    return send_message(params, parse_mode)


def _send_file(peer, file_path, kind, caption="", parse_mode=None, **kwargs):
    options = {"silent": not kwargs.get("notify", True)}
    text = str(caption or "")
    if text and parse_mode:
        parsed = parse_text(text, parse_mode, True)
        text = parsed["caption"]
        options["entities"] = parsed["entities"]
    reply = kwargs.get("replyToMsg") or kwargs.get("reply_to")
    if reply is not None:
        try:
            options["replyTo"] = int(reply.getId()) if hasattr(reply, "getId") else int(reply)
        except Exception:
            pass
    import _ayu_fs
    _ayu.call_async("messages.sendFile", [str(int(peer or 0)), _ayu_fs.norm(file_path), kind, text, options], None)
    return None


def send_photo(peer, file_path, caption="", high_quality=False, account=None, parse_mode=None, **kwargs):
    return _send_file(peer, file_path, "photo", caption, parse_mode, **kwargs)


def send_document(peer, file_path, caption="", account=None, parse_mode=None, **kwargs):
    return _send_file(peer, file_path, "document", caption, parse_mode, **kwargs)


def send_video(peer, file_path, caption="", account=None, parse_mode=None, **kwargs):
    return _send_file(peer, file_path, "video", caption, parse_mode, **kwargs)


def send_audio(peer, file_path, caption="", account=None, parse_mode=None, **kwargs):
    return _send_file(peer, file_path, "audio", caption, parse_mode, **kwargs)


def edit_message(message_obj, text=None, file_path=None, with_spoiler=False, account=None, parse_mode=None, **kwargs):
    if file_path:
        _warn("editing media")
    if text is None or message_obj is None:
        return None
    try:
        dialog_id = int(message_obj.getDialogId())
        message_id = int(message_obj.getId())
    except Exception:
        owner = getattr(message_obj, "messageOwner", None)
        dialog_id = int(getattr(owner, "dialog_id", 0) or 0)
        message_id = int(getattr(owner, "id", 0) or 0)
    if not message_id:
        _warn("edit_message")
        return None
    options = {}
    value = str(text)
    if parse_mode:
        parsed = parse_text(value, parse_mode)
        value = parsed["message"]
        options["entities"] = parsed["entities"]
    else:
        entities = _entities_out(kwargs.get("entities"))
        if entities:
            options["entities"] = entities
    _ayu.call_async("messages.editDialog", [str(dialog_id), message_id, value, options], None)
    return None


class AccountClient:
    def __init__(self, account=0):
        self.account = account

    def __repr__(self):
        return "AccountClient(" + str(self.account) + ")"

    def __eq__(self, other):
        return isinstance(other, AccountClient) and other.account == self.account

    def __hash__(self):
        return hash(self.account)

    def send_request(self, request, fn):
        return send_request(request, fn)

    def send_message(self, params, parse_mode=None):
        return send_message(params, parse_mode)

    def send_text(self, peer, text, parse_mode=None, **kwargs):
        return send_text(peer, text, parse_mode=parse_mode, **kwargs)

    def send_photo(self, peer, file_path, caption="", high_quality=False, parse_mode=None, **kwargs):
        return send_photo(peer, file_path, caption)

    def send_document(self, peer, file_path, caption="", parse_mode=None, **kwargs):
        return send_document(peer, file_path, caption)

    def send_video(self, peer, file_path, caption="", parse_mode=None, **kwargs):
        return send_video(peer, file_path, caption)

    def send_audio(self, peer, file_path, caption="", parse_mode=None, **kwargs):
        return send_audio(peer, file_path, caption)

    def edit_message(self, message_obj, text=None, file_path=None, with_spoiler=False, parse_mode=None, **kwargs):
        return edit_message(message_obj, text)

    def get_user_config(self):
        return get_user_config(self.account)

    def __getattr__(self, name):
        if name.startswith("get_"):
            return lambda *args, **kwargs: _ayu_java.phantom("org.telegram.messenger." + name[4:])()
        raise AttributeError(name)


def get_client(account=None):
    return AccountClient(account or 0)


class NotificationCenterDelegate:
    def __init__(self):
        pass

    def didReceivedNotification(self, id, account, args):
        pass


def log(*args):
    _ayu.log("info", " ".join(str(a) for a in args))


from android_utils import run_on_ui_thread, copy_to_clipboard


def get_current_dialog_id():
    return int(_ayu.call_quiet("messages.currentDialog") or 0)


def show_error_bulletin(text, *args):
    _ayu.call_quiet("ui.toast", str(text))


def _prepare_document(*args, **kwargs):
    return None
