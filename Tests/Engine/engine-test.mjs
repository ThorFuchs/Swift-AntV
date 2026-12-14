// SPDX-License-Identifier: Apache-2.0
// Runs the bundled G2 the way G2Engine does, in a Node vm context without code generation from strings or
// WebAssembly. Text widths come from a fixed stand-in for CoreText, so this checks the scripts, the bundle and
// the post-processing, not the final text layout. The gallery is shared with the Swift tests.
//   node Tests/Engine/engine-test.mjs [output directory for the SVGs]
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const here = path.dirname(new URL(import.meta.url).pathname);
const resources = path.join(here, '../../Sources/AntV/Resources');
const outputDirectory = process.argv[2];

function measureText(font, text) {
  const size = Number(/(\d+(?:\.\d+)?)px/.exec(font)?.[1] ?? 12);
  let width = 0;
  for (const ch of text) width += /[iljtf.,:;'|!]/.test(ch) ? 0.28 : /[mwMW]/.test(ch) ? 0.83 : /[A-Z]/.test(ch) ? 0.67 : 0.55;
  return [width * size, size * 0.72, size * 0.2, size * 0.905, size * 0.212];
}

function createEngine() {
  const context = vm.createContext({}, { codeGeneration: { strings: false, wasm: false } });
  context.__measureText = measureText;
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

const gallery = JSON.parse(fs.readFileSync(path.join(here, 'gallery.json'), 'utf8'));
const engine = createEngine();
const results = {};
for (const [name, spec] of Object.entries(gallery)) {
  const result = await render(engine, spec);
  assert.equal(typeof result.svg, 'string', `${name}: ${result.failure}`);
  const svg = result.svg;
  assert.ok(svg.startsWith('<svg'), `${name}: no root element`);
  assert.ok(!/<script|<foreignObject|\son[a-z]+=/i.test(svg), `${name}: script content`);
  assert.ok(!/\sstyle="/.test(svg), `${name}: CSS left in the SVG`);
  assert.ok(!/<[A-Za-z][^<>]*\s[\w:-]+=[^"'\s>]/.test(svg), `${name}: an attribute value without quotes`);
  for (const match of svg.matchAll(/\sid="([^"]*)"/g)) assert.ok(match[1].startsWith('c-'), `${name}: unprefixed id ${match[1]}`);
  for (const match of svg.matchAll(/href="([^"]*)"/g)) assert.ok(match[1].startsWith('#c-'), `${name}: external href ${match[1]}`);
  for (const match of svg.matchAll(/url\(([^)]*)\)/g)) assert.ok(match[1].startsWith('#c-'), `${name}: external url ${match[1]}`);
  assert.ok((svg.match(/<path|<rect|<line|<circle/g) || []).length > 3, `${name}: nearly empty`);
  results[name] = svg;
  if (outputDirectory) {
    fs.mkdirSync(outputDirectory, { recursive: true });
    fs.writeFileSync(path.join(outputDirectory, `${name}.svg`), svg);
  }
  console.log(`ok ${name} (${svg.length} bytes)`);
}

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

// Nothing can load: fetch and images are gone from the context.
for (const name of ['fetch', 'XMLHttpRequest', 'Image', 'WebSocket']) assert.equal(typeof engine[name], 'undefined', name);
const fetched = await render(engine, { type: 'interval', data: { type: 'fetch', value: 'https://example.com/a.json' }, encode: { x: 'a', y: 'b' } });
assert.equal(fetched.svg, undefined, 'a fetch connector rendered');
console.log('ok no network');
