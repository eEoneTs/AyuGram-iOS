(function (g) {
  var native = g.__ayu;
  var timers = {};
  var seq = 0;
  if (!Object.hasOwn) {
    Object.hasOwn = function (object, key) { return Object.prototype.hasOwnProperty.call(object, key); };
  }
  if (!Array.prototype.toReversed) {
    Object.defineProperty(Array.prototype, "toReversed", { value: function () { return this.slice().reverse(); }, writable: true, configurable: true });
  }
  if (!Array.prototype.at) {
    Object.defineProperty(Array.prototype, "at", { value: function (index) { index = Math.trunc(index) || 0; if (index < 0) { index += this.length; } return this[index]; }, writable: true, configurable: true });
  }
  if (!String.prototype.at) {
    Object.defineProperty(String.prototype, "at", { value: function (index) { index = Math.trunc(index) || 0; if (index < 0) { index += this.length; } return this.charAt(index) || undefined; }, writable: true, configurable: true });
  }
  if (!Array.prototype.findLast) {
    Object.defineProperty(Array.prototype, "findLast", { value: function (fn, self) { for (var i = this.length - 1; i >= 0; i--) { if (fn.call(self, this[i], i, this)) { return this[i]; } } return undefined; }, writable: true, configurable: true });
  }
  g.window = g;
  g.self = g;
  g.name = "";
  g.addEventListener = function () {};
  g.removeEventListener = function () {};
  g.dispatchEvent = function () { return true; };
  g.Event = function (type) { this.type = type; };
  g.CustomEvent = function (type, options) { this.type = type; this.detail = options && options.detail; };
  g.HTMLElement = function () {};
  g.MutationObserver = function () { this.observe = function () {}; this.disconnect = function () {}; };
  g.customElements = { define: function () {} };
  g.XMLHttpRequest = function () {
    this.readyState = 0;
    this.status = 0;
    this.responseText = "";
    this.response = "";
  };
  g.XMLHttpRequest.prototype.open = function () { this.readyState = 1; };
  g.XMLHttpRequest.prototype.setRequestHeader = function () {};
  g.XMLHttpRequest.prototype.overrideMimeType = function () {};
  g.XMLHttpRequest.prototype.getResponseHeader = function () { return null; };
  g.XMLHttpRequest.prototype.getAllResponseHeaders = function () { return ""; };
  g.XMLHttpRequest.prototype.abort = function () {};
  g.XMLHttpRequest.prototype.addEventListener = function () {};
  g.XMLHttpRequest.prototype.send = function () {
    this.readyState = 4;
    this.status = 404;
    if (typeof this.onreadystatechange === "function") {
      try { this.onreadystatechange(); } catch (e) {}
    }
    if (typeof this.onerror === "function") {
      try { this.onerror(); } catch (e) {}
    }
  };
  g.location = { href: "https://plugins.ayugram.local/main.py", origin: "https://plugins.ayugram.local", pathname: "/main.py", protocol: "https:", host: "plugins.ayugram.local", hostname: "plugins.ayugram.local", search: "", hash: "" };
  g.navigator = { userLanguage: "en", language: "en", languages: ["en"], platform: "iPhone", userAgent: "AyuGram" };
  g.document = {
    getElementsByTagName: function () { return [{ src: "https://plugins.ayugram.local/brython.js" }]; },
    currentScript: { src: "https://plugins.ayugram.local/brython.js" },
    querySelectorAll: function () { return []; },
    querySelector: function () { return null; },
    getElementById: function () { return null; },
    createElement: function () { return { style: {}, setAttribute: function () {}, appendChild: function () {}, addEventListener: function () {} }; },
    createTextNode: function () { return {}; },
    body: { appendChild: function () {} },
    documentElement: {},
    addEventListener: function () {},
    dispatchEvent: function () { return true; }
  };
  g.crypto = {
    getRandomValues: function (array) {
      for (var i = 0; i < array.length; i++) {
        array[i] = Math.floor(Math.random() * 4294967296);
      }
      return array;
    },
    randomUUID: function () {
      return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, function (c) {
        var r = Math.random() * 16 | 0;
        return (c === "x" ? r : (r & 3 | 8)).toString(16);
      });
    }
  };
  if (!g.URL) {
    g.URL = function (value, base) {
      var text = String(value);
      var match = /^([a-zA-Z][\w+.-]*):\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(text);
      if (!match) {
        if (base) {
          return new g.URL(String(base).replace(/[^\/]*$/, "") + text);
        }
        throw new TypeError("Invalid URL");
      }
      this.protocol = match[1] + ":";
      this.host = match[2];
      this.hostname = match[2].split(":")[0];
      this.port = match[2].split(":")[1] || "";
      this.pathname = match[3] || "/";
      this.search = match[4] || "";
      this.hash = match[5] || "";
      this.origin = match[1] + "://" + match[2];
      this.href = text;
    };
    g.URL.prototype.toString = function () { return this.href; };
  }
  function schedule(fn, ms, args, repeat) {
    var id = ++seq;
    timers[id] = { fn: fn, args: args, ms: Math.max(0, ms || 0), repeat: repeat };
    native.timer(timers[id].ms, String(id));
    return id;
  }
  g.setTimeout = function (fn, ms) { return schedule(fn, ms, Array.prototype.slice.call(arguments, 2), false); };
  g.setInterval = function (fn, ms) { return schedule(fn, ms, Array.prototype.slice.call(arguments, 2), true); };
  g.clearTimeout = function (id) { delete timers[id]; };
  g.clearInterval = function (id) { delete timers[id]; };
  g.queueMicrotask = function (fn) { Promise.resolve().then(fn); };
  g.__ayuTimer = function (id) {
    var timer = timers[id];
    if (!timer) {
      return;
    }
    if (timer.repeat) {
      native.timer(timer.ms, String(id));
    } else {
      delete timers[id];
    }
    try {
      if (typeof timer.fn === "function") {
        timer.fn.apply(null, timer.args);
      }
    } catch (e) {
      native.log("error", String(e && e.stack ? e.stack : e));
    }
  };
  function line(args) {
    var out = [];
    for (var i = 0; i < args.length; i++) {
      var v = args[i];
      if (typeof v === "string") {
        out.push(v);
      } else {
        try { out.push(JSON.stringify(v)); } catch (e) { out.push(String(v)); }
      }
    }
    return out.join(" ");
  }
  g.console = {
    log: function () { native.log("info", line(arguments)); },
    info: function () { native.log("info", line(arguments)); },
    warn: function () { native.log("warn", line(arguments)); },
    error: function () { native.log("error", line(arguments)); },
    debug: function () {}
  };
})(globalThis);
