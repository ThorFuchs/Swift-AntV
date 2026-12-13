// SPDX-License-Identifier: Apache-2.0
// The bundle's entry: G2, G's canvas and G's SVG renderer, published as one global for host.js.
import { Chart } from '@antv/g2';
import { Canvas } from '@antv/g';
import { Renderer as SVGRenderer } from '@antv/g-svg';

globalThis.__antv = { Chart, Canvas, SVGRenderer };
