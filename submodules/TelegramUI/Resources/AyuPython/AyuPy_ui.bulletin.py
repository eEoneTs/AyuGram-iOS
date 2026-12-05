import _ayu


def _toast(text):
    if text:
        _ayu.call_quiet("ui.toast", str(text))


class BulletinHelper:
    DURATION_SHORT = 1500
    DURATION_LONG = 2750
    DURATION_PROLONG = 5000

    @classmethod
    def show_info(cls, message, fragment=None):
        _toast(message)

    @classmethod
    def show_error(cls, message, fragment=None):
        _toast(message)

    @classmethod
    def show_success(cls, message, fragment=None):
        _toast(message)

    @classmethod
    def show_simple(cls, text, icon_res_id=0, fragment=None):
        _toast(text)

    @classmethod
    def show_two_line(cls, title, subtitle, icon_res_id=0, fragment=None):
        _toast(str(title) + ("\n" + str(subtitle) if subtitle else ""))

    @classmethod
    def show_with_button(cls, text, icon_res_id=0, button_text="", on_click=None, fragment=None, duration=5000):
        if on_click is None:
            _toast(text)
            return

        def done(value, error=None):
            if value:
                _ayu.guard(on_click)
        _ayu.call_async("ui.dialog", [{"title": "", "text": str(text), "buttons": [str(button_text or "OK")], "cancel": True}], lambda value, error=None: done(value is not None and value >= 0))

    @classmethod
    def show_undo(cls, text, on_undo=None, on_action=None, subtitle=None, fragment=None):
        _toast(text)
        if on_action is not None:
            _ayu.later(on_action, 2500)

    @classmethod
    def show_copied_to_clipboard(cls, message=None, fragment=None):
        _toast(message or "Copied to clipboard")

    @classmethod
    def show_link_copied(cls, is_private_link_info=False, fragment=None):
        _toast("Link copied to clipboard")

    @classmethod
    def show_file_saved_to_gallery(cls, is_video=False, amount=1, fragment=None):
        _toast("Saved to gallery")

    @classmethod
    def show_file_saved_to_downloads(cls, file_type=None, amount=1, fragment=None):
        _toast("Saved to downloads")

    @classmethod
    def show_error_with_retry(cls, message, on_retry=None, fragment=None):
        _toast(message)
