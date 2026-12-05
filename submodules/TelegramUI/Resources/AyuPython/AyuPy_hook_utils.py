import _ayu_java


def find_class(class_name):
    if not class_name:
        return None
    return _ayu_java.phantom(str(class_name).replace("$", "."))


def get_private_field(obj, field_name):
    if obj is None:
        return None
    try:
        return getattr(obj, field_name)
    except Exception:
        return None


def set_private_field(obj, field_name, new_value):
    if obj is None:
        return False
    try:
        setattr(obj, field_name, new_value)
        return True
    except Exception:
        return False


def get_static_private_field(clazz, field_name):
    return get_private_field(clazz, field_name)


def set_static_private_field(clazz, field_name, new_value):
    return set_private_field(clazz, field_name, new_value)


def java_class(clazz):
    return clazz


def get_method(clazz, method_name, *param_types):
    return None


def get_constructor(clazz, *param_types):
    return None


def get_field(clazz, field_name):
    return None


from java import jclass, jarray, dynamic_proxy, cast
