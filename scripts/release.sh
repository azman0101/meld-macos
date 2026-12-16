#!/usr/bin/env bash
#
# Construit le DMG corrigé correspondant à un tag, le teste et le publie en
# release GitHub.
#
#   release.sh <tag> build|publish      ex. v3.22.3+105-fix1, v3.24.1-fix1
#
# Le tag donne la version de Meld d'origine et le numéro du correctif.
# Seul publish nécessite GH_TOKEN (droit contents: write).

set -euo pipefail

TAG=$1
MODE=$2
[[ $TAG =~ ^v(3\.22\.3\+105|3\.24\.1)-fix[0-9]+$ ]] || {
  echo "Tag sans empreinte prise en charge : $TAG" >&2
  exit 1
}
CODE=
HERE=$(cd "$(dirname "$0")/.." && pwd)
VERSION=${TAG#v}          # 3.22.3+105-fix1
UPSTREAM=${VERSION%-fix*} # 3.22.3+105

case $UPSTREAM in
  3.22.*)
    URL=https://gitlab.com/api/v4/projects/51547804/packages/generic/meld_macos/$UPSTREAM/Meld-${UPSTREAM}_arm64.dmg
    PATCH=$HERE/patches/meld-3.22-window-placement.patch ;;
  3.24.*)
    # code de 3.24 sur le runtime de 3.22.3+105 : celui de 3.24 écrase les
    # espaces de l'interface (voir README)
    URL=https://gitlab.com/api/v4/projects/51547804/packages/generic/meld_macos/3.22.3+105/Meld-3.22.3+105_arm64.dmg
    CODE=https://gitlab.gnome.org/api/v4/projects/301/packages/generic/meld/$UPSTREAM/Meld-$UPSTREAM-arm64.dmg
    PATCH=$HERE/patches/meld-3.24-window-placement.patch ;;
  *)
    echo "version non prise en charge : $UPSTREAM"; exit 1 ;;
esac

DMG=out/Meld-$VERSION-arm64.dmg
download_verified() {
  local url=$1 file=$2 expected=$3
  [[ $expected =~ ^[0-9a-f]{64}$ ]] || { echo "SHA-256 absent ou invalide pour $url" >&2; return 1; }
  curl --proto '=https' --proto-redir '=https' -fsSL -o "$file" "$url"
  printf '%s  %s\n' "$expected" "$file" | shasum -a 256 -c -
}

case $MODE in
  build)
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    code_path=
    if [[ -n $CODE ]]; then
      code_path=$tmp/code.dmg
      download_verified "$CODE" "$code_path" "${MELD_3241_SHA256:-}"
    fi
    # Homebrew/homebrew-cask, Casks/m/meld.rb, arm64 3.22.3+105
    download_verified "$URL" "$tmp/runtime.dmg" aea65bbe21842e9c2e72c547df996858abbe05b2610c583f5121215556009527
    "$HERE/scripts/repack.sh" "$tmp/runtime.dmg" "$PATCH" "$DMG" "$code_path"
    "$HERE/scripts/placement.sh" /Applications/Meld.app "$VERSION" out
    exit 0 ;;
  publish) ;;
  *) exit 1 ;;
esac

SHA=$(shasum -a 256 "$DMG" | awk '{print $1}')
echo "sha256 $SHA"
# --target : crée le tag sur ce commit s'il n'existe pas (workflow_dispatch)
gh release create "$TAG" "$DMG" --target "$GITHUB_SHA" --title "Meld $VERSION" --notes "\
Meld $UPSTREAM (arm64) avec le correctif du placement de fenêtre (meld#966).

Construit à partir de $URL${CODE:+ (code de Meld : $CODE)}, signé ad hoc seulement.

sha256 : \`$SHA\`"
