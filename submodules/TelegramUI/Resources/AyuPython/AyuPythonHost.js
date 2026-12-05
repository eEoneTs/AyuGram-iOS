(function (g) {
  var B = g.__BRYTHON__;
  var native = g.__ayu;
  var host = null;
  function py() {
    if (!host) {
      host = B.imported["_ayu"];
    }
    return host;
  }
  function invoke(name, args) {
    var module = py();
    if (!module) {
      return undefined;
    }
    var fn = B.$getattr(module, name);
    try {
      return B.$call.apply(null, [fn].concat(args));
    } catch (e) {
      native.log("error", "host " + name + ": " + describe(e));
      return undefined;
    }
  }
  function describe(e) {
    try {
      if (e && (e.__class__ || e.ob_type)) {
        e.__class__ = e.__class__ || e.ob_type;
        var info = B.$getattr(e.__class__, "__name__");
        var args = B.pyobj2jsobj(B.$getattr(e, "args"));
        return info + ": " + (Array.isArray(args) ? args.join(", ") : String(args));
      }
    } catch (x) {}
    return String(e && e.stack ? e.stack : e);
  }
  function text(value) {
    if (value === undefined || value === null) {
      return "";
    }
    if (typeof value === "string") {
      return value;
    }
    try {
      return B.pyobj2jsobj(value);
    } catch (e) {
      return String(value);
    }
  }
  g.__ayuPyBoot = function (modulesJSON, cacheJSON) {
    var modules = JSON.parse(modulesJSON);
    var scripts = {};
    for (var name in modules) {
      var entry = modules[name];
      scripts[name] = entry[1] ? [".py", entry[0], [], 1] : [".py", entry[0], []];
    }
    var previous = g.console.warn;
    g.console.warn = function () {};
    B.update_VFS(scripts);
    g.console.warn = previous;
    if (cacheJSON) {
      try {
        var cache = JSON.parse(cacheJSON);
        for (var key in cache) {
          if (!B.precompiled.hasOwnProperty(key)) {
            B.precompiled[key] = cache[key];
          }
        }
      } catch (e) {}
    }
    B.runPythonSource("import _ayu\n_ayu.boot()\n", { id: "__ayu_boot__" });
    return py() ? "ok" : "failed";
  };
  g.__ayuPyCacheSnapshot = function (knownJSON) {
    var known = {};
    try { known = JSON.parse(knownJSON || "{}"); } catch (e) {}
    var out = {};
    var count = 0;
    for (var key in B.precompiled) {
      if (known[key] || !B.VFS || !B.VFS.hasOwnProperty(key)) {
        continue;
      }
      out[key] = B.precompiled[key];
      count++;
    }
    return count ? JSON.stringify(out) : "";
  };
  function hash(value) {
    var h1 = 0x811c9dc5, h2 = 0x01000193;
    for (var i = 0; i < value.length; i++) {
      var c = value.charCodeAt(i);
      h1 = Math.imul(h1 ^ c, 16777619) >>> 0;
      h2 = Math.imul(h2 + c, 2246822519) >>> 0;
    }
    return h1.toString(16) + h2.toString(16);
  }
  g.__ayuPyLoad = function (source, metaJSON) {
    var name = "_ayup_" + hash(source);
    var entry = {};
    entry[name] = [".py", source, []];
    B.update_VFS(entry);
    return text(invoke("load_plugin", [source, metaJSON, name]));
  };
  g.__ayuEmit = function (name, json) {
    invoke("dispatch_event", [name, json || "{}"]);
  };
  g.__ayuHook = function (name, json) {
    invoke("dispatch_hook", [name, json || "{}"]);
  };
  g.__ayuIntercept = function (name, json) {
    var result = invoke("dispatch_intercept", [name, json || "{}"]);
    var value = text(result);
    return value || JSON.stringify({ cancel: false, data: JSON.parse(json || "{}") });
  };
  g.__ayuResolve = function (id, json, err) {
    invoke("resolve", [id, json || "", err || ""]);
  };
  g.__ayuPySettings = function (pathJSON) {
    return text(invoke("settings_schema", [pathJSON || "[]"]));
  };
  g.__ayuPySettingChanged = function (key, json) {
    invoke("setting_changed", [key, json || "null"]);
  };
  g.__ayuPySettingClicked = function (pathJSON) {
    invoke("setting_clicked", [pathJSON || "[]"]);
  };
  g.__ayuPyAction = function (id) {
    invoke("run_action", [id]);
  };
  g.__ayuPyUnload = function () {
    invoke("unload_plugin", []);
  };
})(globalThis);
