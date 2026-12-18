// SPDX-License-Identifier: Apache-2.0
// The browser surface AntV G2 and its SVG renderer use, for a bare JavaScriptCore context. Loaded after
// DiagramKitWeb's runtime.js, dom.js and canvas.js (WebDOM.install) and before the bundle.
// Host functions defined before this script runs:
//   __measureText(cssFont, text) -> [width, inkAscent, inkDescent, fontAscent, fontDescent] in points
// Nothing here reads files, the network, the clock or the environment. Timers and animation frames queue
// their callbacks for the host, which runs them with __runTimer() until the render completes.
// Errors that reach no caller (a rejected promise nobody handles, an exception in a timer) are collected in
// __lateErrors, so the host can fail a render instead of returning a chart with a mark missing.
'use strict';
(function () {
  const g = globalThis;
  const runtime = g.DiagramKitRuntime;
  const dom = g.DiagramKitDOM;
  if (!runtime || runtime.version !== 1 || !dom || dom.version !== 1 || typeof dom.Context2D !== 'function') {
    throw new Error("DiagramKitWeb's runtime.js, dom.js and canvas.js (version 1) must load first");
  }

  // Fixed clock, seeded Math.random (`__reseed`), timers and animation frames run by the host
  // (`__runTimer`, `__onIdle`, `__resetTimers`), late errors in `__lateErrors`, console messages in
  // `__messages`, no network, and an Image that exists for G's `instanceof Image` checks but can't be created.
  // G2 starts some asynchronous work without awaiting it, so an error there rejects a promise nobody handles;
  // the runtime's promises record it, which needs the bundle's promises to use the global constructor.
  runtime.install();
  g.navigator = { userAgent: 'SwiftAntV', platform: '', maxTouchPoints: 0, language: 'en-US' };

  // The DOM and the offscreen canvas. G finds a font's ascent and descent by drawing text over a red rectangle
  // and scanning the pixels; canvas.js paints each text's ink box from the host's metrics, which is what G reads.
  dom.install();
})();
