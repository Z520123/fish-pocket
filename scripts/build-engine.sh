#!/usr/bin/env bash
# Assemble the engine tree the iOS app bundles as `nodejs-project/`.
# iOS cannot load native addons or run downloaded executables, so the
# install skips lifecycle scripts, resolves platform packages for ios/arm64
# (none exist, so no prebuilt binaries land), and prunes what cannot run
# there or only serves development.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$root/engine"
out="$root/app/build/nodejs-project"

rm -rf "$out"
mkdir -p "$out"
cp "$src/package.json" "$src/main.mjs" "$src/boot.mjs" "$src/ios.patch.yml" "$out/"
cp -R "$src/plugins" "$out/plugins"
cp -R "$src/shims" "$out/shims"
cp -R "$src/runtime" "$out/runtime"
cp -R "$src/skills" "$out/skills"
[ -f "$src/package-lock.json" ] && cp "$src/package-lock.json" "$out/"

(cd "$out" && npm install --omit=dev --os=ios --cpu=arm64 --ignore-scripts --no-audit --no-fund --loglevel=error)

nm="$out/node_modules"
before=$(du -sk "$nm" | cut -f1)
# Native code: Mach-O/ELF addons and executables for other platforms, and the static
# libraries a package ships to link its own addon against (libreoffice-kit's prebuilds).
find "$nm" -type f \( -name '*.node' -o -name '*.dylib' -o -name '*.so' -o -name '*.so.*' -o -name '*.dll' -o -name '*.exe' \
  -o -name '*.a' -o -name '*.lib' \) -delete
# Platform packages npm still placed (no `os` field) and native-only stacks.
rm -rf "$nm"/@deepseek-ai/libreoffice-kit-* "$nm"/sherpa-onnx-* "$nm"/@img/sharp-* \
       "$nm"/node-pty/build "$nm"/node-pty/deps "$nm"/node-pty/prebuilds "$nm"/node-pty/third_party \
       "$nm"/@vscode/ripgrep/bin "$nm"/koffi/build
# Optional for just-bash and useless without its native half; tar -J reports xz as unavailable either way.
rm -rf "$nm"/node-liblzma
# just-bash's own Python (CPython compiled to WebAssembly) runs only with its
# `python` option, which runtime/shell.mjs leaves off: the app embeds CPython
# (runtime/python). Fail rather than ship it if a just-bash update moves it.
jb_python="$nm/just-bash/vendor/cpython-emscripten"
[ -d "$jb_python" ] || { echo "build-engine: just-bash no longer has $jb_python; update the prune" >&2; exit 1; }
rm -rf "$jb_python"
# Packages nothing loads on iOS, as name or name:the packages allowed to depend on it
# (comma-separated; packages pruned here need not be listed).
# - sql.js: just-bash's sqlite3, SQLite compiled to WebAssembly. The shell answers
#   sqlite3 itself and points to node:sqlite (runtime/shell-core.mjs).
# - run, typescript: just-bash's js-exec and its node stand-in (QuickJS, TypeScript to
#   transpile), registered only with the `javascript` option, which runtime/shell-core.mjs
#   leaves off; `node` is the app's own, and Node strips TypeScript itself.
# - playwright-core: DS Bot's headless Chromium (browser fallback of web fetch, browser
#   plugins). iOS has no Chromium to launch, and DS Bot imports it dynamically, the
#   web fetch treating a failed import as no browser.
# - libreoffice-kit and fontkit with what only fontkit uses: the stock Office service,
#   which loads Kit dynamically and is off in ios.patch.yml (no iOS build of LibreOffice).
# Any other package that comes to depend on one of these fails the build: decide whether
# it runs on iOS before shipping it without the package.
unused=(sql.js:just-bash run:just-bash typescript:just-bash playwright-core:ds-bot
        @deepseek-ai/libreoffice-kit:@deepseek-ai/dsh-office-kit fontkit brotli pako @swc/helpers
        clone dfa restructure tiny-inflate unicode-properties unicode-trie)
node - "$out/package-lock.json" "${unused[@]}" <<'EOF'
// Fails when a package outside the list depends on the copy at node_modules/<name>.
const [lockFile, ...entries] = process.argv.slice(2);
const packages = JSON.parse(require('node:fs').readFileSync(lockFile, 'utf8')).packages;
const allowed = new Map(entries.map((entry) => {
  const [name, dependents = ''] = entry.split(':');
  return [name, new Set(dependents.split(',').filter(Boolean))];
}));
const nameOf = (key) => key.slice(key.lastIndexOf('node_modules/') + 'node_modules/'.length);
// Where Node would resolve `name` from the package at `key`.
const resolve = (key, name) => {
  for (let base = key; ; base = base.slice(0, Math.max(0, base.lastIndexOf('/node_modules/')))) {
    const candidate = base ? `${base}/node_modules/${name}` : `node_modules/${name}`;
    if (candidate in packages) return candidate;
    if (!base) return undefined;
  }
};
const unexpected = [];
for (const [key, entry] of Object.entries(packages)) {
  if (allowed.has(nameOf(key)) && key === `node_modules/${nameOf(key)}`) continue;
  for (const field of ['dependencies', 'optionalDependencies', 'peerDependencies']) {
    for (const name of Object.keys(entry[field] ?? {})) {
      if (!allowed.has(name) || resolve(key, name) !== `node_modules/${name}`) continue;
      if (!allowed.get(name).has(nameOf(key))) unexpected.push(`${nameOf(key) || 'the engine'} -> ${name}`);
    }
  }
}
if (unexpected.length) {
  console.error(`build-engine: these now depend on packages the prune removes; update the prune:\n  ${unexpected.join('\n  ')}`);
  process.exit(1);
}
EOF
for entry in "${unused[@]}"; do rm -rf "$nm/${entry%%:*}"; done
# Development-only payload. Licence texts stay: their terms require shipping them
# (a THIRD_PARTY_NOTICES.md too: it carries the notices of code bundled into a file).
# DSH's own packages and ds-bot keep their Markdown and docs/: they read it at
# run time — skills (SKILL.md and its references), the plugin detail page
# (docs/DETAIL*.md with its images, or the README when none is declared), and
# prompt material. Packages these depend on are pruned like any other.
own=( \( -path "$nm/@deepseek-ai/*" -o -path "$nm/ds-bot/*" \) ! -path "$nm/*/node_modules/*" )
find "$nm" -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' \) -delete
find "$nm" -type f \( -name '*.md' -o -name '*.markdown' \) ! \( "${own[@]}" \) \
  ! -iname 'licen[cs]e*' ! -iname '*notice*' ! -iname 'copying*' -delete
find "$nm" -type d \( -name test -o -name tests -o -name __tests__ -o -name docs -o -name example -o -name examples \) \
  ! \( "${own[@]}" \) -prune -exec rm -rf {} +
# Any remaining Mach-O would fail App Store validation and cannot load anyway.
{ find "$nm" -type f -size +1k -print0 | xargs -0 file --mime-type 2>/dev/null | grep -E 'application/x-(mach-binary|executable|sharedlib|archive)' || true; } | cut -d: -f1 | while read -r f; do rm -f "$f"; done
# Bin links into what was pruned above: a dangling link in the bundle fails App Store validation.
find "$nm" -type l ! -exec test -e {} \; -delete
# Apache-2.0 notices a bundled package leaves out of its npm tarball ship beside it.
for notice in "$src"/notices/*.NOTICE; do
  [ -e "$notice" ] || continue
  name="$(basename "$notice" .NOTICE)"
  [ -d "$nm/$name" ] && cp "$notice" "$nm/$name/NOTICE"
done
# Signing tools on the device flatten symlinks into text files; expand them here so
# the installed bundle has real files (e.g. the require-builtin iOS shim, .bin links).
while IFS= read -r link; do
  target="$(readlink "$link")"
  case "$target" in /*) ;; *) target="$(dirname "$link")/$target" ;; esac
  if [ -d "$target" ]; then rm -f "$link" && cp -R "$target" "$link"
  elif [ -f "$target" ]; then rm -f "$link" && cp "$target" "$link"
  fi
done < <(find "$out" -type l)
after=$(du -sk "$nm" | cut -f1)
echo "engine: $out ($((before/1024)) MB -> $((after/1024)) MB)"
