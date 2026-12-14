// SPDX-License-Identifier: Apache-2.0
// The browser surface AntV G2 and its SVG renderer use, for a bare JavaScriptCore context. Loaded before the bundle.
// Host functions defined before this script runs:
//   __measureText(cssFont, text) -> [width, inkAscent, inkDescent, fontAscent, fontDescent] in points
// Nothing here reads files, the network, the clock or the environment. Timers and animation frames queue
// their callbacks for the host, which runs them with __runTimer() until the render completes.
// Errors that reach no caller (a rejected promise nobody handles, an exception in a timer) are collected in
// __lateErrors, so the host can fail a render instead of returning a chart with a mark missing.
'use strict';
(function () {
  const g = globalThis;
  g.window = g;
  g.self = g;
  g.globalThis = g;

  // --- Fixed time and seeded randomness -------------------------------------------------------------
  const FIXED = Date.UTC(2000, 0, 1);
  const RealDate = Date;
  class FixedDate extends RealDate {
    constructor(...args) { super(...(args.length ? args : [FIXED])); }
    static now() { return FIXED; }
    getFullYear() { return this.getUTCFullYear(); }
    getMonth() { return this.getUTCMonth(); }
    getDate() { return this.getUTCDate(); }
    getDay() { return this.getUTCDay(); }
    getHours() { return this.getUTCHours(); }
    getMinutes() { return this.getUTCMinutes(); }
    getSeconds() { return this.getUTCSeconds(); }
    getMilliseconds() { return this.getUTCMilliseconds(); }
    getTimezoneOffset() { return 0; }
    setFullYear(...a) { return this.setUTCFullYear(...a); }
    setMonth(...a) { return this.setUTCMonth(...a); }
    setDate(...a) { return this.setUTCDate(...a); }
    setHours(...a) { return this.setUTCHours(...a); }
    setMinutes(...a) { return this.setUTCMinutes(...a); }
    setSeconds(...a) { return this.setUTCSeconds(...a); }
    setMilliseconds(...a) { return this.setUTCMilliseconds(...a); }
    toString() { return this.toUTCString(); }
    toDateString() { return this.toUTCString().slice(0, 16); }
    toTimeString() { return this.toUTCString().slice(17); }
    toLocaleString() { return this.toISOString(); }
    toLocaleDateString() { return this.toISOString().slice(0, 10); }
    toLocaleTimeString() { return this.toISOString().slice(11, 19); }
  }
  g.Date = new Proxy(FixedDate, { apply: () => new FixedDate().toString() });
  let clock = 0;
  g.performance = { now: () => clock, timeOrigin: FIXED, mark() {}, measure() {} };

  let seed = 0x5eed;
  Math.random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  g.__reseed = () => { seed = 0x5eed; };

  // --- Errors that reach no caller ---------------------------------------------------------------------------
  // G2 starts some asynchronous work without awaiting it (a mark's components, for example), so an error in it
  // rejects a promise nobody handles and the chart renders without that mark. The bundle creates its promises
  // with the global constructor (its async functions are compiled to generators), so a subclass sees them:
  // a promise counts as handled once anything calls its `then` (`catch` and `finally` call `then` too).
  const lateErrors = [];
  g.__lateErrors = lateErrors;
  const describe = (error) => String((error && error.message) || error);
  const NativePromise = Promise;
  const nativeThen = NativePromise.prototype.then;
  let internal = false;
  class TrackedPromise extends NativePromise {
    constructor(executor) {
      super(executor);
      if (internal) return;
      internal = true;
      try {
        nativeThen.call(this, undefined, (reason) => {
          // Checked after the reactions queued with this one have run.
          NativePromise.resolve().then(() => { if (!this.handled) lateErrors.push(describe(reason)); });
        });
      } finally {
        internal = false;
      }
    }
    then(onFulfilled, onRejected) {
      this.handled = true;
      return super.then(onFulfilled, onRejected);
    }
  }
  g.Promise = TrackedPromise;

  // --- Timers and animation frames, run by the host -----------------------------------------------------
  const timers = [];
  let timerSequence = 0;
  const schedule = (callback, delay, frame) => {
    const id = ++timerSequence;
    timers.push({ id, callback, at: clock + Math.max(0, Number(delay) || 0), frame });
    return id;
  };
  const cancel = (id) => {
    const index = timers.findIndex((timer) => timer.id === id);
    if (index >= 0) timers.splice(index, 1);
  };
  g.setTimeout = (callback, delay, ...args) => schedule(() => callback(...args), delay, false);
  g.clearTimeout = cancel;
  // An interval reschedules itself under the same id until it is cleared.
  g.setInterval = (callback, delay, ...args) => {
    const period = Math.max(1, Number(delay) || 0);
    let id = 0;
    const tick = () => { timers.push({ id, callback: tick, at: clock + period, frame: false }); callback(...args); };
    id = schedule(tick, period, false);
    return id;
  };
  g.clearInterval = cancel;
  g.requestAnimationFrame = (callback) => schedule(() => callback(clock), 16, true);
  g.cancelAnimationFrame = cancel;
  g.queueMicrotask = g.queueMicrotask || ((callback) => Promise.resolve().then(callback));
  // Runs the earliest timer and advances the virtual clock to it; returns whether one ran.
  // With nothing left to run it calls __onIdle, which the host script sets to end a render that can't finish.
  g.__runTimer = () => {
    if (!timers.length) {
      if (typeof g.__onIdle === 'function') g.__onIdle();
      return false;
    }
    let next = 0;
    for (let i = 1; i < timers.length; i++) {
      if (timers[i].at < timers[next].at || (timers[i].at === timers[next].at && timers[i].id < timers[next].id)) next = i;
    }
    const [timer] = timers.splice(next, 1);
    clock = Math.max(clock, timer.at);
    try {
      timer.callback();
    } catch (error) {
      lateErrors.push(describe(error));
    }
    return true;
  };
  g.__resetTimers = () => { timers.length = 0; clock = 0; lateErrors.length = 0; };

  const messages = [];
  g.__messages = messages;
  const record = (level) => (...args) => { if (messages.length < 100) messages.push(level + ': ' + args.map(String).join(' ')); };
  g.console = { log: record('log'), info: record('info'), warn: record('warn'), error: record('error'), debug() {}, trace() {} };

  // --- Environment queried by G ---------------------------------------------------------------------------
  g.devicePixelRatio = 1;
  g.navigator = { userAgent: 'SwiftAntV', platform: '', maxTouchPoints: 0, language: 'en-US' };
  g.location = { href: 'about:blank', protocol: 'about:', host: '', hostname: '', origin: 'null', search: '', hash: '' };
  g.addEventListener = () => {};
  g.removeEventListener = () => {};
  g.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {} });
  g.getComputedStyle = () => ({ getPropertyValue: () => '' });
  for (const name of ['fetch', 'XMLHttpRequest', 'WebSocket', 'EventSource', 'Image', 'OffscreenCanvas', 'Worker', 'importScripts']) {
    try { delete g[name]; } catch (e) { /* not configurable */ }
  }
  // G checks whether a marker symbol is an image with `symbol instanceof Image`, which needs the name to exist.
  // This one can't be created, so it never holds a source and never loads anything.
  g.Image = class Image {
    constructor() { throw new Error('images are not available'); }
  };

  // --- A minimal DOM ---------------------------------------------------------------------------------------
  class Node {
    constructor(document, type) {
      this.ownerDocument = document;
      this.nodeType = type;
      this.childNodes = [];
      this.parentNode = null;
    }
    get parentElement() { return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null; }
    get firstChild() { return this.childNodes[0] || null; }
    get lastChild() { return this.childNodes[this.childNodes.length - 1] || null; }
    get nextSibling() {
      if (!this.parentNode) return null;
      const siblings = this.parentNode.childNodes;
      return siblings[siblings.indexOf(this) + 1] || null;
    }
    get previousSibling() {
      if (!this.parentNode) return null;
      const siblings = this.parentNode.childNodes;
      return siblings[siblings.indexOf(this) - 1] || null;
    }
    appendChild(child) { return this.insertBefore(child, null); }
    insertBefore(child, reference) {
      if (child.nodeType === 11) {
        for (const node of child.childNodes.slice()) this.insertBefore(node, reference);
        return child;
      }
      if (child.parentNode) child.parentNode.removeChild(child);
      const index = reference ? this.childNodes.indexOf(reference) : -1;
      child.parentNode = this;
      if (index < 0) this.childNodes.push(child); else this.childNodes.splice(index, 0, child);
      return child;
    }
    removeChild(child) {
      const index = this.childNodes.indexOf(child);
      if (index >= 0) this.childNodes.splice(index, 1);
      child.parentNode = null;
      return child;
    }
    replaceChild(child, old) { this.insertBefore(child, old); return this.removeChild(old); }
    remove() { if (this.parentNode) this.parentNode.removeChild(this); }
    contains(node) { for (let n = node; n; n = n.parentNode) if (n === this) return true; return false; }
    hasChildNodes() { return this.childNodes.length > 0; }
    get textContent() { return this.childNodes.map((child) => child.textContent).join(''); }
    set textContent(value) {
      for (const child of this.childNodes) child.parentNode = null;
      this.childNodes = [];
      if (value !== '' && value != null) this.appendChild(new Text(this.ownerDocument, String(value)));
    }
    addEventListener() {}
    removeEventListener() {}
    dispatchEvent() { return true; }
  }

  class Text extends Node {
    constructor(document, data) { super(document, 3); this.data = data; }
    get textContent() { return this.data; }
    set textContent(value) { this.data = String(value); }
  }

  // Markup set through innerHTML; the SVG renderer writes escaped text, gradient stops and the
  // <tspan>s of wrapped labels this way. It writes some attribute values without quotes
  // (`<tspan x=0 dy="11">`), which HTML allows and XML doesn't, so they are quoted here.
  const quoteAttributes = (markup) => markup.replace(/<[A-Za-z][^<>]*>/g,
    (tag) => tag.replace(/(\s[A-Za-z_:][\w:.-]*)=([^\s"'=<>`]+)/g, '$1="$2"'));

  class Raw extends Node {
    constructor(document, markup) { super(document, -1); this.markup = quoteAttributes(markup); }
    get textContent() { return this.markup.replace(/<[^>]*>/g, ''); }
  }

  class Fragment extends Node { constructor(document) { super(document, 11); } }

  class Style {
    setProperty(name, value) { this[name] = String(value); }
    removeProperty(name) { delete this[name]; }
    getPropertyValue(name) { return this[name] || ''; }
  }

  class Element extends Node {
    constructor(document, namespace, name) {
      super(document, 1);
      this.namespaceURI = namespace;
      this.tagName = name;
      this.nodeName = name;
      this.localName = name;
      this.attributes = new Map();
      this.style = new Style();
    }
    setAttribute(name, value) { this.attributes.set(String(name), String(value)); }
    setAttributeNS(namespace, name, value) { this.attributes.set(String(name), String(value)); }
    getAttribute(name) { return this.attributes.has(name) ? this.attributes.get(name) : null; }
    getAttributeNS(namespace, name) { return this.getAttribute(name); }
    hasAttribute(name) { return this.attributes.has(name); }
    removeAttribute(name) { this.attributes.delete(name); }
    removeAttributeNS(namespace, name) { this.attributes.delete(name); }
    get id() { return this.getAttribute('id') || ''; }
    set id(value) { this.setAttribute('id', value); }
    get children() { return this.childNodes.filter((child) => child.nodeType === 1); }
    get childElementCount() { return this.children.length; }
    get firstElementChild() { return this.children[0] || null; }
    set innerHTML(markup) {
      for (const child of this.childNodes) child.parentNode = null;
      this.childNodes = [];
      if (markup !== '' && markup != null) this.appendChild(new Raw(this.ownerDocument, String(markup)));
    }
    get innerHTML() { return this.childNodes.map((child) => serialize(child, this.namespaceURI)).join(''); }
    get clientWidth() { return Number(this.getAttribute('width')) || 0; }
    get clientHeight() { return Number(this.getAttribute('height')) || 0; }
    getBoundingClientRect() {
      return { x: 0, y: 0, left: 0, top: 0, right: this.clientWidth, bottom: this.clientHeight, width: this.clientWidth, height: this.clientHeight };
    }
    // Supports the selectors G's SVG renderer uses: `#id`, `[name=value]` and a tag name.
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    querySelectorAll(selector) { return collect(this, matcher(String(selector))); }
    getElementsByTagName(name) { return collect(this, (node) => node.nodeType === 1 && node.tagName === name); }
    getContext(kind) { return this.tagName === 'canvas' && kind === '2d' ? (this.context = this.context || new Context2D(this)) : null; }
    toDataURL() { throw new Error('canvas images are not available'); }
    focus() {}
    blur() {}
  }

  // A 2D context that measures text with CoreText. G finds a font's ascent and descent by drawing text
  // over a red rectangle and scanning the pixels, so getImageData returns that picture from the metrics.
  class Context2D {
    constructor(canvas) {
      this.canvas = canvas;
      this.font = '10px sans-serif';
      this.textBaseline = 'alphabetic';
      this.fillStyle = '#000';
      this.text = null;
    }
    measureText(text) {
      const m = g.__measureText(String(this.font), String(text));
      return {
        width: m[0],
        actualBoundingBoxAscent: m[1],
        actualBoundingBoxDescent: m[2],
        fontBoundingBoxAscent: m[3],
        fontBoundingBoxDescent: m[4],
        actualBoundingBoxLeft: 0,
        actualBoundingBoxRight: m[0],
      };
    }
    fillRect() { this.text = null; }
    fillText(text, x, y) { this.text = { text: String(text), y: Number(y), font: String(this.font) }; }
    clearRect() { this.text = null; }
    getImageData(x, y, width, height) {
      width = Math.max(1, width | 0);
      height = Math.max(1, height | 0);
      const data = new Uint8ClampedArray(width * height * 4);
      for (let i = 0; i < data.length; i += 4) { data[i] = 255; data[i + 3] = 255; }
      if (this.text) {
        const m = g.__measureText(this.text.font, this.text.text);
        const top = Math.max(0, Math.round(this.text.y - Math.ceil(m[1])));
        const bottom = Math.min(height - 1, Math.round(this.text.y + Math.ceil(m[2]) - 1));
        for (let row = top; row <= bottom; row++) data[row * width * 4] = 0;
      }
      return { width, height, data };
    }
    save() {} restore() {} scale() {} translate() {} rotate() {} setTransform() {} resetTransform() {} transform() {}
    beginPath() {} closePath() {} moveTo() {} lineTo() {} arc() {} rect() {} fill() {} stroke() {} clip() {}
    strokeText() {} drawImage() {} setLineDash() {}
    createLinearGradient() { return { addColorStop() {} }; }
    createRadialGradient() { return { addColorStop() {} }; }
    createPattern() { return null; }
  }

  class Document extends Node {
    constructor() {
      super(null, 9);
      this.ownerDocument = this;
      this.documentElement = new Element(this, null, 'html');
      this.head = new Element(this, null, 'head');
      this.body = new Element(this, null, 'body');
      this.documentElement.appendChild(this.head);
      this.documentElement.appendChild(this.body);
      this.appendChild(this.documentElement);
      this.defaultView = g;
    }
    createElementNS(namespace, name) { return new Element(this, namespace, String(name)); }
    createElement(name) { return new Element(this, null, String(name).toLowerCase()); }
    createTextNode(text) { return new Text(this, String(text)); }
    createDocumentFragment() { return new Fragment(this); }
    getElementById(id) { return collect(this, (node) => node.nodeType === 1 && node.getAttribute('id') === id)[0] || null; }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    querySelectorAll(selector) { return collect(this, matcher(String(selector))); }
  }

  function matcher(selector) {
    let match;
    if ((match = /^#([^\s.#[\]]+)$/.exec(selector))) return (node) => node.nodeType === 1 && node.getAttribute('id') === match[1];
    if ((match = /^\[([\w-]+)=["']?([^"'\]]*)["']?\]$/.exec(selector))) return (node) => node.nodeType === 1 && node.getAttribute(match[1]) === match[2];
    if (/^[a-zA-Z][\w-]*$/.test(selector)) return (node) => node.nodeType === 1 && node.tagName === selector;
    throw new Error('unsupported selector: ' + selector);
  }

  function collect(node, predicate, out = []) {
    for (const child of node.childNodes) {
      if (predicate(child)) out.push(child);
      collect(child, predicate, out);
    }
    return out;
  }

  // XML serialization. Text and attribute values escape &, <, > (and " in attributes).
  const escapeText = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const escapeAttribute = (s) => escapeText(s).replace(/"/g, '&quot;');
  function serialize(node, parentNamespace) {
    if (node.nodeType === 3) return escapeText(node.data);
    if (node.nodeType === -1) return node.markup;
    if (node.nodeType === 9 || node.nodeType === 11) return node.childNodes.map((child) => serialize(child, null)).join('');
    let out = '<' + node.tagName;
    if (node.namespaceURI && node.namespaceURI !== parentNamespace && !node.attributes.has('xmlns')) {
      out += ` xmlns="${node.namespaceURI}"`;
    }
    node.attributes.forEach((value, key) => { out += ` ${key}="${escapeAttribute(value)}"`; });
    if (!node.childNodes.length) return out + '/>';
    return out + '>' + node.childNodes.map((child) => serialize(child, node.namespaceURI)).join('') + `</${node.tagName}>`;
  }
  g.XMLSerializer = class XMLSerializer { serializeToString(node) { return serialize(node, null); } };
  g.document = new Document();
  g.Element = Element;
  g.HTMLElement = Element;
  g.SVGElement = Element;
  g.Node = Node;
})();
