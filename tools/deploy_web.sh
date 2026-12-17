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
# 캐시 문제 방지: 게임 데이터 파일 이름에 내용 해시를 붙인다 (새로 배포하면 항상 새 파일을 받는다)
python3 - <<'PY'
import hashlib, json, os, re
d = "build/web"
for f in os.listdir(d):
    if re.match(r"index-[0-9a-f]{8}\.pck$", f):
        os.remove(os.path.join(d, f))
h = hashlib.md5(open(f"{d}/index.pck", "rb").read()).hexdigest()[:8]
name = f"index-{h}.pck"
os.replace(f"{d}/index.pck", f"{d}/{name}")
html = open(f"{d}/index.html", encoding="utf-8").read()
m = re.search(r"const GODOT_CONFIG = (\{.*?\});", html)
cfg = json.loads(m.group(1))
cfg["mainPack"] = name
cfg["fileSizes"][name] = cfg["fileSizes"].pop("index.pck")
html = html.replace(m.group(1), json.dumps(cfg, ensure_ascii=False, separators=(",", ":")))
open(f"{d}/index.html", "w", encoding="utf-8").write(html)
print("데이터 파일:", name)
PY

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
