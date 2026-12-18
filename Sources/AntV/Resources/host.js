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

  // G2 applies a theme to the node it is set on and the marks of a view, but not to the views and marks that
  // composite nodes (spaceFlex, spaceLayer, repeatMatrix, facets, …) lay out. The root's theme is passed down
  // to every child; a child's own theme settings take precedence, and a child with its own theme type
  // passes that one down instead.
  function inheritTheme(node, theme) {
    if (!node || typeof node !== 'object' || !Array.isArray(node.children)) return;
    for (const child of node.children) {
      if (!child || typeof child !== 'object' || Array.isArray(child)) continue;
      const own = child.theme && typeof child.theme === 'object' ? child.theme : {};
      child.theme = Object.assign({}, theme, own);
      inheritTheme(child, child.theme);
    }
  }

  // G2's dark themes keep the light theme's near-black for text marks and the titles of continuous legends,
  // which then can't be read. Where a node's theme is dark, they get the dark theme's text colour unless the
  // theme already sets one; a mark's own style still wins over the theme.
  const darkThemes = new Set(['dark', 'classicDark']);
  const darkTextFill = '#fff';
  function withDarkText(node) {
    if (!node || typeof node !== 'object') return;
    const theme = node.theme;
    if (theme && typeof theme === 'object' && darkThemes.has(theme.type)) {
      const text = theme.text && typeof theme.text === 'object' ? theme.text : {};
      const style = text.text && typeof text.text === 'object' ? text.text : {};
      const legend = theme.legendContinuous && typeof theme.legendContinuous === 'object' ? theme.legendContinuous : {};
      node.theme = Object.assign({}, theme, {
        text: Object.assign({}, text, { text: Object.assign({ fill: darkTextFill }, style) }),
        legendContinuous: Object.assign({ titleFill: darkTextFill }, legend),
      });
    }
    if (Array.isArray(node.children)) for (const child of node.children) withDarkText(child);
  }

  const escapeRegExp = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

  // Normalizes the serialized SVG: CSS translations become SVG transforms (G never sets both on one element),
  // the root's transparent CSS background goes (the SVG has none of its own), and IDs are renumbered in document order under the prefix. G numbers
  // its elements with process-wide counters, so without renumbering the output would depend on earlier renders.
  // G also writes one ID on several elements (the backgrounds of a mark's labels, for example); each repeat gets
  // an ID of its own, and references (`url(#…)`, `href="#…"`) keep pointing to the first element, the one a
  // browser resolves them to.
  function finish(svg, prefix) {
    let out = svg
      .replace(/ style="transform:translate\((-?[\d.e+-]+)px, (-?[\d.e+-]+)px\)"/g, ' transform="translate($1,$2)"')
      .replace(/ style="background:transparent"/g, '');
    const ids = new Map();
    for (const match of out.matchAll(/\sid="([^"]*)"/g)) if (!ids.has(match[1])) ids.set(match[1], prefix + ids.size);
    if (ids.size) {
      const alternatives = [...ids.keys()].sort((a, b) => b.length - a.length).map(escapeRegExp).join('|');
      const reference = new RegExp(`(\\sid="|url\\(#|href="#)(${alternatives})(?=[")])`, 'g');
      const defined = new Set();
      let next = ids.size;
      out = out.replace(reference, (_, lead, id) => {
        if (!lead.endsWith('id="') || !defined.has(id)) {
          if (lead.endsWith('id="')) defined.add(id);
          return lead + ids.get(id);
        }
        return lead + prefix + next++;
      });
    }
    return out;
  }

  const lateErrors = g.__lateErrors;
  // Virtual milliseconds G2 gets to finish drawing after its render promise resolves.
  const settlingTime = 100;
  const lateFailure = () => 'G2 failed while drawing the chart: ' + [...new Set(lateErrors)].join('; ');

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
    // A render that runs out of work before its promise settles ends with the errors that stopped it.
    g.__onIdle = () => {
      if (lateErrors.length) settle({ failure: lateFailure() });
      if (state.done && container) container.remove();
    };
    try {
      const spec = withoutAnimation(JSON.parse(specJSON));
      const width = Number(spec.width) || Number(options.width);
      const height = Number(spec.height) || Number(options.height);
      if (options.theme) spec.theme = Object.assign({}, spec.theme, { type: options.theme });
      if (spec.theme && typeof spec.theme === 'object') inheritTheme(spec, spec.theme);
      withDarkText(spec);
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
      // G2 keeps drawing after its render promise resolves (asynchronous work it doesn't await), so the SVG
      // is taken after a settling time on the virtual clock, and only if nothing failed in the meantime.
      const drawn = () => {
        try {
          if (lateErrors.length) throw new Error(lateFailure());
          const root = container.firstChild;
          if (!root) throw new Error('G2 produced no SVG');
          settle({ svg: finish(new g.XMLSerializer().serializeToString(root), String(options.idPrefix)), width, height });
        } catch (e) {
          settle({ failure: String((e && e.message) || e) });
        }
        try { chart.destroy(); } catch (e) { /* the SVG is already serialized */ }
        container.remove();
      };
      chart.render().then(
        () => { g.setTimeout(drawn, settlingTime); },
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
