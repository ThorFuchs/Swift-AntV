// SPDX-License-Identifier: Apache-2.0
// The browser surface AntV G2 and its SVG renderer use, for a bare JavaScriptCore context. Loaded after
// DiagramKitWeb's dom.js, which provides the DOM, and before the bundle.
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

  // --- The DOM: DiagramKitWeb's dom.js, loaded before this script ------------------------------------------
  const dom = g.DiagramKitDOM;
  if (!dom || dom.version !== 1) throw new Error("DiagramKitWeb's dom.js (DiagramKitDOM version 1) must load first");
  dom.install();

  // G finds a font's ascent and descent by drawing text over a red rectangle and scanning the pixels, and
  // dom.js draws no text. So, in this context only, getImageData returns that picture from the metrics of
  // the last text drawn: white rows, with the rows the ink covers marked in the first column.
  const context2D = dom.Context2D.prototype;
  context2D.fillText = function (text, x, y) { this._text = { text: String(text), y: Number(y), font: String(this.font) }; };
  context2D.fillRect = function () { this._text = null; };
  context2D.clearRect = function () { this._text = null; };
  context2D.getImageData = function (x, y, width, height) {
    width = Math.max(1, width | 0);
    height = Math.max(1, height | 0);
    const data = new Uint8ClampedArray(width * height * 4);
    for (let i = 0; i < data.length; i += 4) { data[i] = 255; data[i + 3] = 255; }
    if (this._text) {
      const m = dom.metrics(this._text.font, this._text.text);
      const top = Math.max(0, Math.round(this._text.y - Math.ceil(m.inkAscent)));
      const bottom = Math.min(height - 1, Math.round(this._text.y + Math.ceil(m.inkDescent) - 1));
      for (let row = top; row <= bottom; row++) data[row * width * 4] = 0;
    }
    return { width, height, data };
  };
})();
