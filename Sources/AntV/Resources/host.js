// SPDX-License-Identifier: Apache-2.0
// Renders a G2 chart specification to SVG with the bundled G2, G and SVG renderer. Loaded after the bundle.
// The host runs timers with __runTimer() until the returned state is done.
'use strict';
(function () {
  const g = globalThis;
  const { Chart, Canvas, SVGRenderer } = g.__antv;

  // Turns off animation on every mark and view, recursively; a static render has no time to animate in.
  function withoutAnimation(node) {
    if (Array.isArray(node)) return node.map(withoutAnimation);
    if (!node || typeof node !== 'object') return node;
    const copy = {};
    for (const [key, value] of Object.entries(node)) copy[key] = key === 'children' ? withoutAnimation(value) : value;
    if (typeof copy.type === 'string') copy.animate = false;
    return copy;
  }

  const escapeRegExp = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

  // Normalizes the serialized SVG: CSS translations become SVG transforms (G never sets both on one element),
  // G's invalid `style="normal"` goes, and IDs are renumbered in document order under the prefix. G numbers
  // its elements with process-wide counters, so without renumbering the output would depend on earlier renders.
  function finish(svg, prefix) {
    let out = svg
      .replace(/ style="transform:translate\((-?[\d.e+-]+)px, (-?[\d.e+-]+)px\);"/g, ' transform="translate($1,$2)"')
      .replace(/ style="normal"/g, '');
    const ids = new Map();
    for (const match of out.matchAll(/\sid="([^"]*)"/g)) if (!ids.has(match[1])) ids.set(match[1], prefix + ids.size);
    if (ids.size) {
      const alternatives = [...ids.keys()].sort((a, b) => b.length - a.length).map(escapeRegExp).join('|');
      const reference = new RegExp(`(\\sid="|url\\(#|href="#)(${alternatives})(?=[")])`, 'g');
      out = out.replace(reference, (_, lead, id) => lead + ids.get(id));
    }
    return out;
  }

  // Starts a render and returns its state.
  g.g2Render = (specJSON, options) => {
    const state = { done: false, result: null };
    g.__reseed();
    g.__resetTimers();
    g.__messages.length = 0;
    const settle = (result) => {
      if (state.done) return;
      state.done = true;
      state.result = Object.assign(result, { messages: g.__messages.slice() });
    };
    let container = null;
    try {
      const spec = withoutAnimation(JSON.parse(specJSON));
      const width = Number(spec.width) || Number(options.width);
      const height = Number(spec.height) || Number(options.height);
      if (options.theme) spec.theme = Object.assign({}, spec.theme, { type: options.theme });
      container = g.document.createElement('div');
      g.document.body.appendChild(container);
      const canvas = new Canvas({
        container,
        width,
        height,
        renderer: new SVGRenderer(),
        document: g.document,
        offscreenCanvas: g.document.createElement('canvas'),
        devicePixelRatio: 1,
        requestAnimationFrame: g.requestAnimationFrame,
        cancelAnimationFrame: g.cancelAnimationFrame,
        supportsPointerEvents: false,
        supportsTouchEvents: false,
      });
      const chart = new Chart({ canvas, width, height, autoFit: false });
      chart.options(Object.assign({}, spec, { width, height, autoFit: false }));
      chart.render().then(
        () => {
          try {
            const root = container.firstChild;
            if (!root) throw new Error('G2 produced no SVG');
            settle({ svg: finish(new g.XMLSerializer().serializeToString(root), String(options.idPrefix)), width, height });
          } catch (e) {
            settle({ failure: String((e && e.message) || e) });
          }
          try { chart.destroy(); } catch (e) { /* the SVG is already serialized */ }
          container.remove();
        },
        (e) => {
          settle({ failure: String((e && e.message) || e) });
          container.remove();
        },
      );
    } catch (e) {
      settle({ failure: String((e && e.message) || e) });
      if (container) container.remove();
    }
    return state;
  };

  g.g2Info = () => ({ ready: typeof Chart === 'function' });
})();
