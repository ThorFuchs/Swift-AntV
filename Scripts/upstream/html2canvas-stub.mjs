// SPDX-License-Identifier: Apache-2.0
// Replaces html2canvas in the bundle. G only uses it to draw HTML elements, which charts here never contain;
// leaving it out also removes its network code.
export default function html2canvas() {
  throw new Error('HTML elements are not available');
}
