/* dc-lite: a small, independent renderer for the design boards in DESIGN/project/*.dc.html,
 * so they can be viewed offline (open DESIGN/index.html).
 *
 * It supports the subset of the board format these files use:
 *   <x-dc> template, <helmet>, {{ dotted.path }} holes in text and attributes,
 *   <sc-for list as>, <sc-if value>, <dc-import name ...props>,
 *   on<Event>="{{ fn }}" handlers, and a script with `class Component extends DCLogic`
 *   (constructor, state, setState, renderVals, componentDidMount).
 *
 * tools/build_viewer.py bundles this file with every board and canvas.json into
 * DESIGN/project/support.js, which each board already loads (<script src="./support.js">).
 * Part of P2P Stream Play, GPL-3.0.
 */
(function () {
  "use strict";
  var BOARDS = window.DC_BOARDS || {};
  var HOLE = /\{\{\s*([^}]*?)\s*\}\}/g;
  var ONLY_HOLE = /^\s*\{\{\s*([^}]*?)\s*\}\}\s*$/;
  var BOOL_PROPS = { checked: 1, disabled: 1, selected: 1, hidden: 1, readonly: 1 };
  var nextId = 1;
  var helmetsDone = {};

  // ---- values -------------------------------------------------------------
  function lookup(expr, scope) {
    expr = expr.trim();
    if (expr === "true") return true;
    if (expr === "false") return false;
    if (expr === "null") return null;
    if (expr === "undefined" || expr === "") return undefined;
    if (/^-?\d+(\.\d+)?$/.test(expr)) return parseFloat(expr);
    var q = expr.match(/^(['"])(.*)\1$/);
    if (q) return q[2];
    var parts = expr.split(".");
    var v = scope;
    for (var i = 0; i < parts.length; i++) {
      if (v === null || v === undefined) return undefined;
      v = v[parts[i]];
    }
    return v;
  }
  function str(v) { return v === undefined || v === null ? "" : String(v); }
  function fill(text, scope) { return text.replace(HOLE, function (_, e) { return str(lookup(e, scope)); }); }
  function attrValue(text, scope) {
    var m = text.match(ONLY_HOLE);
    return m ? lookup(m[1], scope) : fill(text, scope);
  }
  function camel(name) { return name.replace(/-([a-z])/g, function (_, c) { return c.toUpperCase(); }); }

  // ---- a board's source ---------------------------------------------------
  var parsed = {};
  function parseBoard(name) {
    if (parsed[name]) return parsed[name];
    var src = BOARDS[name + ".dc.html"];
    if (!src) throw new Error("dc-lite: no board named " + name);
    var doc = new DOMParser().parseFromString(src, "text/html");
    parsed[name] = fromDocument(doc, name);
    return parsed[name];
  }
  function fromDocument(doc, name) {
    var x = doc.querySelector("x-dc");
    var script = doc.querySelector("script[data-dc-script]");
    var props = {};
    try { props = JSON.parse((script && script.getAttribute("data-props")) || "{}"); } catch (e) { /* keep {} */ }
    var defaults = {};
    Object.keys(props).forEach(function (k) {
      if (k.charAt(0) !== "$" && props[k] && "default" in props[k]) defaults[k] = props[k]["default"];
    });
    var Cls;
    try {
      Cls = new Function("DCLogic", (script ? script.textContent : "") + "\n;return typeof Component !== 'undefined' ? Component : DCLogic;")(DCLogic);
    } catch (e) {
      console.error("dc-lite: script error in", name, e);
      Cls = DCLogic;
    }
    var helmet = x && x.querySelector(":scope > helmet");
    return { name: name, template: x, helmet: helmet, Cls: Cls, defaults: defaults };
  }
  function addHelmet(board) {
    if (!board.helmet || helmetsDone[board.name]) return;
    helmetsDone[board.name] = 1;
    Array.prototype.forEach.call(board.helmet.childNodes, function (n) {
      if (n.nodeType === 1) document.head.appendChild(document.importNode(n, true));
    });
  }

  // ---- components ---------------------------------------------------------
  function DCLogic(props) { this.props = props || {}; this.state = {}; }
  DCLogic.prototype.renderVals = function () { return {}; };
  DCLogic.prototype.setState = function (patch) {
    var next = typeof patch === "function" ? patch(this.state, this.props) : patch;
    this.state = Object.assign({}, this.state, next);
    if (this.__inst) this.__inst.update();
  };
  window.DCLogic = DCLogic;

  function Instance(board, props) {
    this.board = board;
    this.id = nextId++;
    this.children = [];
    this.logic = new board.Cls(Object.assign({}, board.defaults, props));
    this.logic.props = Object.assign({}, board.defaults, this.logic.props, props);
    this.logic.__inst = this;
    this.host = null;
    this.mounted = false;
    addHelmet(board);
  }
  Instance.prototype.setProps = function (props) {
    this.logic.props = Object.assign({}, this.board.defaults, props);
  };
  // Build fresh nodes for this component (children components render inline).
  Instance.prototype.build = function () {
    var vals = {};
    try { vals = this.logic.renderVals() || {}; } catch (e) { console.error("dc-lite: renderVals failed in", this.board.name, e); }
    var ctx = { inst: this, n: 0 };
    var out = document.createDocumentFragment();
    var tpl = this.board.template;
    if (tpl) {
      Array.prototype.forEach.call(tpl.childNodes, function (c) {
        if (c.nodeType === 1 && c.tagName.toLowerCase() === "helmet") return;
        buildNode(c, vals, ctx, out);
      });
    }
    return out;
  };
  Instance.prototype.update = function () {
    if (!this.host) return;
    var fresh = this.build();
    patchChildren(this.host, fresh);
    bindHosts(this);
  };
  Instance.prototype.mountInto = function (host) {
    this.host = host;
    host.textContent = "";
    host.appendChild(this.build());
    // the first render too: only patched nodes were bound, so nothing answered a click until something else redrew
    Array.prototype.forEach.call(host.childNodes, bindTree);
    bindHosts(this);
    mountAll(this);
  };
  function mountAll(inst) {
    inst.children.forEach(mountAll);
    if (!inst.mounted) {
      inst.mounted = true;
      if (typeof inst.logic.componentDidMount === "function") {
        try { inst.logic.componentDidMount(); } catch (e) { console.error(e); }
      }
    }
  }
  // After a patch, point every child component at its live host element.
  function bindHosts(inst) {
    inst.children.forEach(function (child) {
      var el = inst.host && inst.host.querySelector('[data-dc-host="' + child.id + '"]');
      if (el) child.host = el;
      bindHosts(child);
    });
    if (inst.mounted) inst.children.forEach(mountAll);
  }

  function buildNode(node, scope, ctx, parent) {
    if (node.nodeType === 3) {
      parent.appendChild(document.createTextNode(fill(node.nodeValue, scope)));
      return;
    }
    if (node.nodeType !== 1) return;
    var tag = node.tagName.toLowerCase();
    if (tag === "sc-for") {
      var list = lookup((node.getAttribute("list") || "").replace(/^\s*\{\{|\}\}\s*$/g, ""), scope) || [];
      var as = node.getAttribute("as") || "item";
      Array.prototype.forEach.call(list, function (item, i) {
        var s = Object.create(scope);
        s[as] = item;
        s.index = i;
        Array.prototype.forEach.call(node.childNodes, function (c) { buildNode(c, s, ctx, parent); });
      });
      return;
    }
    if (tag === "sc-if") {
      if (attrValue(node.getAttribute("value") || "", scope)) {
        Array.prototype.forEach.call(node.childNodes, function (c) { buildNode(c, scope, ctx, parent); });
      }
      return;
    }
    if (tag === "dc-import") {
      var props = {};
      Array.prototype.forEach.call(node.attributes, function (a) {
        if (a.name === "name" || a.name.indexOf("hint-") === 0) return;
        props[camel(a.name)] = attrValue(a.value, scope);
      });
      var slot = ctx.n++;
      var inst = ctx.inst;
      var child = inst.children[slot];
      var name = node.getAttribute("name");
      if (!child || child.board.name !== name) {
        child = new Instance(parseBoard(name), props);
        inst.children[slot] = child;
      } else {
        child.setProps(props);
      }
      var host = document.createElement("div");
      host.setAttribute("data-dc-host", String(child.id));
      host.style.display = "contents";
      host.appendChild(child.build());
      parent.appendChild(host);
      return;
    }
    // a fresh element (not a clone), so raw "{{…}}" values never reach the DOM, e.g. an SVG d="{{path}}"
    var el = node.namespaceURI ? document.createElementNS(node.namespaceURI, node.localName) : document.createElement(node.localName);
    var handlers = null;
    Array.prototype.forEach.call(node.attributes, function (a) {
      var name = a.name;
      if (name.indexOf("hint-") === 0) return;
      if (/^on[a-z]+$/i.test(name) && a.value.indexOf("{{") >= 0) {
        var fn = attrValue(a.value, scope);
        if (typeof fn === "function") (handlers = handlers || {})[eventName(name, node)] = fn;
        return;
      }
      if (a.value.indexOf("{{") < 0) { setAttr(el, a, a.value); return; }
      var v = attrValue(a.value, scope);
      if (BOOL_PROPS[name] && typeof v === "boolean") {
        if (v) el.setAttribute(name, "");
      } else {
        setAttr(el, a, str(v));
      }
    });
    el.__on = handlers;
    Array.prototype.forEach.call(node.childNodes, function (c) { buildNode(c, scope, ctx, el); });
    parent.appendChild(el);
  }
  // Boards refer to some images by "/_blob/<id>" URLs; offline, use the same file from DESIGN/icons/ (viewer/assets.json).
  function localAsset(value) {
    var map = window.DC_ASSETS;
    return map && map[value] ? "../" + map[value] : value;
  }
  function setAttr(el, a, value) {
    if ((a.name === "src" || a.name === "href") && value.indexOf("/_blob/") === 0) value = localAsset(value);
    try {
      if (a.namespaceURI) el.setAttributeNS(a.namespaceURI, a.name, value);
      else el.setAttribute(a.name, value);
    } catch (e) { /* a name the DOM refuses, e.g. from a typo in a board */ }
  }
  function eventName(attr, el) {
    var n = attr.slice(2).toLowerCase();
    if (n === "change" && el.tagName === "INPUT") {
      var t = (el.getAttribute("type") || "text").toLowerCase();
      if (t !== "checkbox" && t !== "radio") return "input";
    }
    if (n === "doubleclick") return "dblclick";
    return n;
  }

  // ---- patching (keeps focus, scroll and child state) ----------------------
  function bindEvents(el) {
    var on = el.__on || {};
    el.__bound = el.__bound || {};
    Object.keys(on).forEach(function (type) {
      if (el.__bound[type]) return;
      el.__bound[type] = true;
      el.addEventListener(type, function (e) {
        var f = el.__on && el.__on[type];
        if (f) f(e);
      });
    });
  }
  function bindTree(root) {
    if (root.nodeType !== 1) return;
    bindEvents(root);
    var all = root.querySelectorAll("*");
    for (var i = 0; i < all.length; i++) bindEvents(all[i]);
  }
  function patchChildren(live, fresh) {
    var a = Array.prototype.slice.call(live.childNodes);
    var b = Array.prototype.slice.call(fresh.childNodes);
    for (var i = 0; i < b.length; i++) {
      var n = b[i];
      var o = a[i];
      if (!o) { live.appendChild(n); bindTree(n); continue; }
      if (o.nodeType !== n.nodeType || (o.nodeType === 1 && (o.tagName !== n.tagName || o.namespaceURI !== n.namespaceURI ||
          o.getAttribute("data-dc-host") !== n.getAttribute("data-dc-host")))) {
        live.replaceChild(n, o); bindTree(n); continue;
      }
      if (o.nodeType === 3) { if (o.nodeValue !== n.nodeValue) o.nodeValue = n.nodeValue; continue; }
      if (o.nodeType !== 1) continue;
      patchAttrs(o, n);
      o.__on = n.__on;
      bindEvents(o);
      patchChildren(o, n);
    }
    for (var j = a.length - 1; j >= b.length; j--) live.removeChild(a[j]);
  }
  function patchAttrs(o, n) {
    Array.prototype.slice.call(o.attributes).forEach(function (a) { if (!n.hasAttribute(a.name)) o.removeAttribute(a.name); });
    Array.prototype.forEach.call(n.attributes, function (a) {
      if (o.getAttribute(a.name) !== a.value) o.setAttribute(a.name, a.value);
    });
    if (o.tagName === "INPUT" || o.tagName === "TEXTAREA" || o.tagName === "SELECT") {
      var v = n.getAttribute("value");
      if (v !== null && o.value !== v && document.activeElement !== o) o.value = v;
      if (o.type === "checkbox" || o.type === "radio") o.checked = n.hasAttribute("checked");
    }
  }

  // ---- boot: render this page's own board ----------------------------------
  function boot() {
    var x = document.querySelector("body > x-dc, x-dc");
    if (!x || x.__dc) return;
    x.__dc = true;
    var name = (location.pathname.split("/").pop() || "").replace(/\.dc\.html$/, "");
    var board = fromDocument(document, name || "page");
    // keep the template, render into a fresh element in its place
    var host = document.createElement("div");
    host.className = "dc-root";
    x.parentNode.insertBefore(host, x);
    x.style.display = "none";
    // an inert copy (DOMParser), so a live clone does not set raw "{{…}}" attributes again
    board.template = new DOMParser().parseFromString("<!doctype html><body>" + x.outerHTML, "text/html").body.firstElementChild;
    parsed[board.name] = board;
    addHelmet(board);
    new Instance(board, {}).mountInto(host);
  }
  window.DCLite = { boot: boot, boards: BOARDS };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();
