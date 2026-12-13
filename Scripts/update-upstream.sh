#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Builds the bundled G2 engine from the npm lockfile, or checks the committed bundle against it.
# Policy: adopt an upstream version only after it has been public for at least two weeks.
#   Scripts/update-upstream.sh <g2> <g> <g-svg> <esbuild>   pin new versions (dependencies resolved as of two weeks
#                                                          ago), update the lockfile, bundle and licences
#   Scripts/update-upstream.sh --check                     rebuild from the committed lockfile and compare
# The lockfile pins every package by registry integrity; `npm ci` verifies them. esbuild bundles Scripts/upstream/
# entry.mjs into one classic script, with html2canvas replaced by a stub; nothing in the packages is edited.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPSTREAM="$ROOT/Scripts/upstream"
DEST="$ROOT/Sources/AntV/Resources/antv"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
NPM_FLAGS=(--ignore-scripts --no-audit --no-fund)
PACKAGES=(@antv/g2 @antv/g @antv/g-svg esbuild)

cp "$UPSTREAM/entry.mjs" "$UPSTREAM/html2canvas-stub.mjs" "$WORK/"
if [[ "${1:-}" == "--check" ]]; then
  MODE=check
  cp "$UPSTREAM/package.json" "$UPSTREAM/package-lock.json" "$WORK/"
else
  MODE=update
  [[ $# -eq 4 ]] || { echo "usage: Scripts/update-upstream.sh <g2> <g> <g-svg> <esbuild> | --check" >&2; exit 1; }
  VERSIONS=("$@")
  for i in 0 1 2 3; do
    [[ "${VERSIONS[$i]}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Use exact stable versions (for example 5.4.8)" >&2; exit 1; }
    npm view "${PACKAGES[$i]}" time --json | python3 -I -c '
import datetime, json, sys
published = datetime.datetime.fromisoformat(json.load(sys.stdin)[sys.argv[2]].replace("Z", "+00:00"))
age = datetime.datetime.now(datetime.timezone.utc) - published
print(f"{sys.argv[1]} {sys.argv[2]} published {published:%Y-%m-%d}, {age.days} days ago")
if age < datetime.timedelta(days=14):
    sys.exit("The version is younger than two weeks; wait before adopting it.")' "${PACKAGES[$i]}" "${VERSIONS[$i]}"
  done
  printf '{\n  "name": "swift-antv-upstream",\n  "private": true,\n  "dependencies": {\n    "@antv/g": "%s",\n    "@antv/g-svg": "%s",\n    "@antv/g2": "%s"\n  },\n  "devDependencies": {\n    "esbuild": "%s"\n  }\n}\n' \
    "${VERSIONS[1]}" "${VERSIONS[2]}" "${VERSIONS[0]}" "${VERSIONS[3]}" > "$WORK/package.json"
  BEFORE="$(python3 -I -c 'import datetime; print((datetime.date.today() - datetime.timedelta(days=14)).isoformat())')"
  (cd "$WORK" && npm install --package-lock-only --before="$BEFORE" "${NPM_FLAGS[@]}")
fi

(cd "$WORK" && npm ci "${NPM_FLAGS[@]}" > /dev/null)
mkdir -p "$WORK/out"
(cd "$WORK" && node_modules/.bin/esbuild entry.mjs --bundle --format=iife --minify --target=es2020 --platform=browser \
  --legal-comments=eof --alias:html2canvas=./html2canvas-stub.mjs --metafile=meta.json --log-level=warning \
  --outfile=out/antv.js)

# The licence of every package that has code in the bundle, from the metafile and the lockfile.
python3 -I - "$WORK" <<'PY' > "$WORK/out/THIRD-PARTY.md"
import json, pathlib, re, sys
work = pathlib.Path(sys.argv[1])
lock = json.load(open(work / "package-lock.json"))["packages"]
meta = json.load(open(work / "meta.json"))
inputs = meta["outputs"]["out/antv.js"]["inputs"]
packages = set()
for path, info in inputs.items():
    if info["bytesInOutput"] == 0 or "node_modules/" not in path:
        continue
    rest = path.rsplit("node_modules/", 1)[1]
    parts = rest.split("/")
    name = "/".join(parts[:2]) if parts[0].startswith("@") else parts[0]
    key = path[: path.rindex("node_modules/")] + "node_modules/" + name
    packages.add(key)
MIT_TERMS = """Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""
rows = []
for key in sorted(packages, key=lambda k: (k.rsplit("node_modules/", 1)[1], k)):
    entry = lock[key]
    name = key.rsplit("node_modules/", 1)[1]
    directory = work / key
    files = sorted(p for p in directory.iterdir() if re.match(r"(?i)^licen[cs]e", p.name))
    if files:
        text = files[0].read_text(encoding="utf-8").replace("\r\n", "\n").strip()
    elif entry.get("license") == "MIT":
        # A few AntV packages ship without a licence file; their package.json declares MIT.
        manifest = json.load(open(directory / "package.json"))
        author = manifest.get("author")
        author = author.get("name") if isinstance(author, dict) else author
        text = (f"The package ships no licence file. Its package.json declares the MIT License"
                f"{f' and names {author} as author' if author else ''}.\n\n" + MIT_TERMS)
    else:
        sys.exit(f"{name}: no licence file")
    rows.append((name, entry["version"], entry.get("license", "see text"), text))
allowed = {"MIT", "ISC", "BSD-2-Clause", "BSD-3-Clause", "Apache-2.0", "0BSD", "MIT AND ISC"}
for name, version, licence, _ in rows:
    if licence not in allowed:
        sys.exit(f"{name} {version}: licence {licence} needs review")
print("# Third-party notices for the bundled G2\n")
print("<!-- Generated by Scripts/update-upstream.sh; do not edit. -->\n")
print("`Sources/AntV/Resources/antv/antv.js` is built by esbuild from the npm packages below, at the versions")
print("pinned in `Scripts/upstream/package-lock.json`. The bundle also keeps the packages' licence comments at")
print("its end. Apps that distribute Swift-AntV must reproduce these notices.\n")
print("| Component | Version | Licence |\n| --- | --- | --- |")
for name, version, licence, _ in rows:
    print(f"| {name} | {version} | {licence} |")
seen = set()
for name, version, _, text in rows:
    if (name, version) in seen:
        continue
    seen.add((name, version))
    print(f"\n## {name} {version}\n\n```text\n{text}\n```")
PY

python3 -I - "$WORK/package-lock.json" "$WORK/out/antv.js" "${PACKAGES[@]}" <<'PY' > "$WORK/out/Upstream.json"
import hashlib, json, sys
lock = json.load(open(sys.argv[1]))["packages"]
packages = {name: {"version": lock["node_modules/" + name]["version"], "npmIntegrity": lock["node_modules/" + name]["integrity"]}
            for name in sys.argv[3:]}
digest = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
print(json.dumps({"packages": packages, "files": {"antv.js": digest}}, indent=2))
PY

if [[ "$MODE" == check ]]; then
  cmp -s "$WORK/out/antv.js" "$DEST/antv.js" || { echo "antv.js differs from the bundle built from the lockfile" >&2; exit 1; }
  cmp -s "$WORK/out/THIRD-PARTY.md" "$ROOT/Licenses/THIRD-PARTY.md" || { echo "Licenses/THIRD-PARTY.md is out of date" >&2; exit 1; }
  python3 -I -c 'import json, sys; a, b = (json.load(open(p)) for p in sys.argv[1:]); sys.exit(0 if a["packages"] == b["packages"] and a["files"] == b["files"] else "Upstream.json is out of date")' \
    "$WORK/out/Upstream.json" "$ROOT/Upstream.json"
  echo "The bundle, licences and Upstream.json match the lockfile."
  exit 0
fi

mkdir -p "$DEST"
cp "$WORK/out/antv.js" "$DEST/antv.js"
cp "$WORK/out/THIRD-PARTY.md" "$ROOT/Licenses/THIRD-PARTY.md"
python3 -I - "$WORK/out/Upstream.json" "$ROOT/Upstream.json" <<'PY'
import json, pathlib, sys
new = json.load(open(sys.argv[1]))
path = pathlib.Path(sys.argv[2])
manifest = json.load(open(path)) if path.exists() else {}
manifest.update(new)
path.write_text(json.dumps(manifest, indent=2) + "\n")
PY
cp "$WORK/package.json" "$WORK/package-lock.json" "$UPSTREAM/"
echo "Bundled G2 $(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["packages"]["@antv/g2"]["version"])' "$ROOT/Upstream.json")."
echo "Now: set G2Renderer.g2Version, run node Tests/Engine/engine-test.mjs, bump ArtworkKey.currentRevision if output can change."
