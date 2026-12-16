#!/usr/bin/env bash
# 웹 버전을 빌드해서 GitHub Pages(gh-pages 브랜치)에 올린다. (Spell Arena와 같은 방식)
# 사용법: tools/deploy_web.sh
# 결과 주소: https://fine-tuner.github.io/hide-and-dance/
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_URL=$(git remote get-url origin)

mkdir -p build/web
touch build/.gdignore
godot --headless --path . --export-release "Web" build/web/index.html 2>&1 | grep -E "ERROR" || true
test -f build/web/index.wasm

TMP=$(mktemp -d)
cp -R build/web/. "$TMP/"
touch "$TMP/.nojekyll"   # GitHub Pages가 파일을 가공하지 않게
cd "$TMP"
git init -q -b gh-pages
git config user.name "$(git -C "$OLDPWD" config user.name)"
git config user.email "$(git -C "$OLDPWD" config user.email)"
git add -A
git commit -q -m "웹 빌드 $(date '+%Y-%m-%d %H:%M')"
git push -q -f "$REPO_URL" gh-pages
cd - > /dev/null
rm -rf "$TMP"
echo "올림: https://fine-tuner.github.io/hide-and-dance/ (반영까지 1~2분)"
