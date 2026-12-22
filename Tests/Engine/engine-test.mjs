// SPDX-License-Identifier: Apache-2.0
// Runs the bundled G2 the way G2Engine does, in a Node vm context without code generation from strings or
// WebAssembly. Text widths come from a fixed stand-in for CoreText, so this checks the scripts, the bundle and
// the post-processing, not the final text layout. The gallery is shared with the Swift tests; the example
// catalogue in Examples/Catalog is rendered too, in the light and the dark theme.
//   node Tests/Engine/engine-test.mjs [output directory for the SVGs]
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const here = path.dirname(new URL(import.meta.url).pathname);
const resources = path.join(here, '../../Sources/AntV/Resources');
const outputDirectory = process.argv[2];
// DiagramKitWeb's runtime.js, dom.js and canvas.js load before the prelude, as in G2Engine. DIAGRAMKIT_WEB
// names their folder; otherwise it is the Swift-DiagramKit checkout that `swift package resolve` makes.
const webScripts = process.env.DIAGRAMKIT_WEB
  ?? path.join(here, '../../.build/checkouts/Swift-DiagramKit/Sources/DiagramKitWeb/Resources');

function measureText(font, text) {
  const size = Number(/(\d+(?:\.\d+)?)px/.exec(font)?.[1] ?? 12);
  let width = 0;
  for (const ch of text) width += /[iljtf.,:;'|!]/.test(ch) ? 0.28 : /[mwMW]/.test(ch) ? 0.83 : /[A-Z]/.test(ch) ? 0.67 : 0.55;
  return [width * size, size * 0.72, size * 0.2, size * 0.905, size * 0.212];
}

function createEngine() {
  const context = vm.createContext({}, { codeGeneration: { strings: false, wasm: false } });
  context.__measureText = measureText;
  for (const script of ['runtime.js', 'dom.js', 'canvas.js']) {
    vm.runInContext(fs.readFileSync(path.join(webScripts, script), 'utf8'), context, { filename: script });
  }
  for (const script of ['prelude.js', 'antv/antv.js', 'host.js']) {
    vm.runInContext(fs.readFileSync(path.join(resources, script), 'utf8'), context, { filename: script });
  }
  return context;
}

// Mirrors G2Engine.run: start the render, then run timers until it is done.
async function render(context, spec, options = {}) {
  const state = context.g2Render(JSON.stringify(spec), { width: 640, height: 480, idPrefix: 'c-', theme: null, ...options });
  for (let step = 0, idle = 0; !state.done; step++) {
    assert.ok(step < 1_000_000, 'the render did not complete');
    await Promise.resolve();
    idle = context.__runTimer() ? 0 : idle + 1;
    assert.ok(idle <= 8, 'the render stopped without a result');
  }
  return state.result;
}

// Errors that G2 raises after its render promise settles reach no caller; they still mean a mark is missing.
const lateErrors = [];
process.on('unhandledRejection', (error) => lateErrors.push(String(error?.message ?? error)));

function check(name, result) {
  assert.equal(typeof result.svg, 'string', `${name}: ${result.failure}`);
  const svg = result.svg;
  assert.ok(svg.startsWith('<svg'), `${name}: no root element`);
  assert.ok(!/<script|<foreignObject|\son[a-z]+=/i.test(svg), `${name}: script content`);
  assert.ok(!/\sstyle="/.test(svg), `${name}: CSS left in the SVG`);
  assert.ok(!/<[A-Za-z][^<>]*\s[\w:-]+=[^"'\s>]/.test(svg), `${name}: an attribute value without quotes`);
  const ids = new Set();
  for (const match of svg.matchAll(/\sid="([^"]*)"/g)) {
    assert.ok(match[1].startsWith('c-'), `${name}: unprefixed id ${match[1]}`);
    assert.ok(!ids.has(match[1]), `${name}: duplicate id ${match[1]}`);
    ids.add(match[1]);
  }
  for (const match of svg.matchAll(/(?:url\(#|href="#)([^")]*)/g)) assert.ok(ids.has(match[1]), `${name}: dangling reference ${match[1]}`);
  for (const match of svg.matchAll(/href="([^"]*)"/g)) assert.ok(match[1].startsWith('#c-'), `${name}: external href ${match[1]}`);
  for (const match of svg.matchAll(/url\(([^)]*)\)/g)) assert.ok(match[1].startsWith('#c-'), `${name}: external url ${match[1]}`);
  assert.ok((svg.match(/<path|<rect|<line|<circle/g) || []).length > 3, `${name}: nearly empty`);
  return svg;
}

function save(name, svg) {
  if (!outputDirectory) return;
  const file = path.join(outputDirectory, `${name}.svg`);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, svg);
}

const gallery = JSON.parse(fs.readFileSync(path.join(here, 'gallery.json'), 'utf8'));
const engine = createEngine();
const results = {};
for (const [name, spec] of Object.entries(gallery)) {
  const svg = check(name, await render(engine, spec));
  results[name] = svg;
  save(name, svg);
  console.log(`ok ${name} (${svg.length} bytes)`);
}

// The example catalogue: every listed file, at its size, in the light and the dark theme.
const catalogue = path.join(here, '../../Examples/Catalog');
const manifest = JSON.parse(fs.readFileSync(path.join(catalogue, 'catalog.json'), 'utf8'));
let examples = 0;
for (const kind of manifest.types) {
  assert.deepEqual(kind.examples.slice(0, 3).map((example) => example.tier), manifest.tiers, `${kind.id}: one example per tier`);
  assert.ok(kind.examples.slice(3).every((example) => example.tier === undefined), `${kind.id}: variations follow the tiers`);
  for (const example of kind.examples) {
    const [width, height] = example.size ?? [760, 480];
    const spec = JSON.parse(fs.readFileSync(path.join(catalogue, example.file), 'utf8'));
    for (const theme of [null, 'dark']) {
      const name = `${example.file.replace(/\.json$/, '')}${theme ? '-dark' : ''}`;
      const svg = check(name, await render(engine, spec, { width, height, theme }));
      for (let i = 0; i < 20; i++) await new Promise((resolve) => setImmediate(resolve));
      assert.deepEqual(lateErrors, [], `${name}: errors after rendering`);
      save(`catalog/${name}`, svg);
    }
    examples++;
  }
}
console.log(`ok ${examples} catalogue examples in the light and the dark theme`);

assert.ok(results.bar.includes('Games sold'), 'the title is missing');
assert.ok(/<tspan x="0"/.test(results.pack), 'wrapped labels lost their lines');
assert.ok(results.expression.includes('3 units') && results.expression.includes('5 units'), 'expressions were not evaluated');

// Determinism: a second engine, renders in reverse order.
const second = createEngine();
for (const name of Object.keys(gallery).reverse()) {
  assert.equal((await render(second, gallery[name])).svg, results[name], `${name}: output differs between engines`);
}
console.log('ok deterministic across engines and order');

// Themes change the drawing; the dark theme draws light text.
const dark = await render(engine, gallery.bar, { theme: 'dark' });
assert.notEqual(dark.svg, results.bar);
console.log('ok dark theme');

// Nothing can load: fetch is gone from the context, and the only Image is a name for `instanceof` checks
// that can't be created.
for (const name of ['fetch', 'XMLHttpRequest', 'WebSocket']) assert.equal(typeof engine[name], 'undefined', name);
assert.equal(typeof engine.Image, 'function');
assert.throws(() => vm.runInContext('new Image()', engine), /images are not available/);
assert.equal(vm.runInContext('({}) instanceof Image', engine), false);
const fetched = await render(engine, { type: 'interval', data: { type: 'fetch', value: 'https://example.com/a.json' }, encode: { x: 'a', y: 'b' } });
assert.equal(fetched.svg, undefined, 'a fetch connector rendered');
console.log('ok no network');

// Marker symbols are checked with `instanceof Image`: connectors and badge labels draw.
const connector = check('connector', await render(engine, {
  type: 'view',
  data: [{ x: 'A', y: 10 }, { x: 'B', y: 20 }],
  children: [
    { type: 'interval', encode: { x: 'x', y: 'y' } },
    { type: 'connector', data: [{ x1: 'A', x2: 'B', y1: 10, y2: 20 }], encode: { x: ['x1', 'x2'], y: ['y1', 'y2'] }, labels: [{ text: '+100%' }] },
  ],
}));
assert.ok(connector.includes('+100%'), 'the connector label is missing');
const badge = check('badge', await render(engine, {
  type: 'view',
  data: [{ a: 'A', b: 3 }, { a: 'B', b: 5 }],
  children: [
    { type: 'interval', encode: { x: 'a', y: 'b' } },
    { type: 'text', encode: { x: 'a', y: 'b', text: 'b' }, style: { shape: 'badge' } },
  ],
}));
assert.ok(/<path[^>]*fill="rgba\(23,131,255/.test(badge), 'the badge is missing');
console.log('ok connector and badge');

// Errors G2 raises after its render promise resolves fail the render instead of dropping a mark.
const late = await render(engine, { type: 'link', data: [{ x: 1, y: 1, x1: 2, y1: 2 }], encode: { x: ['x', 'x1'], y: ['y', 'y1'] }, style: { shape: 'arrow' } });
assert.equal(late.svg, undefined, 'a chart with a failed mark rendered');
assert.match(late.failure, /^G2 failed while drawing the chart: .*Unknown Component: shape\.link\.arrow/);
// So do exceptions in timers and promises nobody handles.
engine.__resetTimers();
engine.setTimeout(() => { throw new Error('timer failed'); }, 0);
assert.equal(engine.__runTimer(), true);
vm.runInContext('Promise.reject(new Error("nobody listened")); Promise.reject(new Error("handled")).catch(() => {});', engine);
for (let i = 0; i < 5; i++) await Promise.resolve();
assert.deepEqual([...engine.__lateErrors], ['timer failed', 'nobody listened']);
// The next render starts clean.
check('bar after errors', await render(engine, gallery.bar));
console.log('ok late errors');

// Themes reach the children of composite nodes; a child's own theme wins.
const lightText = /fill="rgba\(29,33,41,1\)"/;
const panels = (children) => ({ type: 'spaceFlex', children });
const panel = (extra = {}) => Object.assign({ type: 'interval', data: [{ a: 'A', b: 3 }, { a: 'B', b: 5 }], encode: { x: 'a', y: 'b' } }, extra);
const composed = check('composed dark', (await render(engine, panels([panel(), panel()]), { theme: 'dark' })));
assert.ok(!lightText.test(composed) && /fill="rgba\(255,255,255,1\)"/.test(composed), 'composed panels kept dark text in the dark theme');
const own = check('composed own theme', (await render(engine, panels([panel(), panel({ theme: { type: 'light' } })]), { theme: 'dark' })));
assert.ok(lightText.test(own), "a child's own theme was replaced");
const facet = check('facet dark', (await render(engine, {
  type: 'facetRect',
  data: [{ g: 'x', a: 'A', b: 3 }, { g: 'y', a: 'B', b: 5 }],
  encode: { x: 'g' },
  children: [{ type: 'interval', encode: { x: 'a', y: 'b' } }],
}, { theme: 'dark' })));
assert.ok(!lightText.test(facet), 'facet axes kept dark text in the dark theme');
console.log('ok themes in composite nodes');

// Text marks and continuous legend titles read on dark themes, unless the chart sets their colour.
const textMark = (style = {}) => ({ type: 'text', data: [{ a: 'A', b: 3, t: 'hello' }], encode: { x: 'a', y: 'b', text: 't' }, style });
const fillOf = (svg, text) => /fill="([^"]*)"[^<>]*>[^<]*$/.exec(svg.slice(0, svg.indexOf(`>${text}<`) + 1))?.[1];
assert.equal(fillOf((await render(engine, textMark())).svg, 'hello'), 'rgba(29,33,41,1)');
for (const theme of ['dark', 'classicDark']) {
  assert.equal(fillOf((await render(engine, textMark(), { theme })).svg, 'hello'), 'rgba(255,255,255,1)', theme);
}
assert.equal(fillOf((await render(engine, Object.assign(textMark(), { theme: { type: 'classicDark' } }))).svg, 'hello'), 'rgba(255,255,255,1)');
assert.equal(fillOf((await render(engine, textMark({ fill: '#F59E0B' }), { theme: 'dark' })).svg, 'hello'), 'rgba(245,158,11,1)');
const continuous = { type: 'point', data: [{ a: 1, b: 3, c: 1 }, { a: 2, b: 4, c: 5 }], encode: { x: 'a', y: 'b', color: 'c' }, legend: { color: { title: 'Heat' } } };
assert.equal(fillOf((await render(engine, continuous, { theme: 'dark' })).svg, 'Heat'), 'rgba(255,255,255,1)');
console.log('ok text on dark themes');
