#!/usr/bin/env bash
# Export de la configuration des stacks vers <depot>/stacks/<stack>/
#
# - copie le compose (et le Dockerfile sauf option "nodockerfile") ;
# - remplace les identifiants internes Dokploy (labels dokploy.*.id) par des
#   variables ${DOKPLOY_*_ID} DANS LA COPIE SEULEMENT ;
# - génère .env.example : noms de variables uniquement, jamais de valeur ;
# - ne copie JAMAIS de .env, données, volumes, bases, certificats ou clés.
#
# Lit scripts/stacks.list (nom|chemin|options). Idempotent : peut être relancé.
# Ne fait aucune opération git, ne touche à aucun fichier en service.
set -euo pipefail
umask 022

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIST="$REPO/scripts/stacks.list"
OUT="$REPO/stacks"
COMPOSE_NAMES=(docker-compose.yml docker-compose.yaml compose.yml compose.yaml)

fail() { echo "ERREUR: $*" >&2; exit 1; }
warn() { echo "ATTENTION: $*" >&2; }

[ -f "$LIST" ] || fail "scripts/stacks.list introuvable"
mkdir -p "$OUT"

# Mot-clé "nom=" des affectations d'un .env (stdin -> stdout), sans aucune valeur.
# Commentaires et lignes vides conservés ; un commentaire du type "# NOM=valeur"
# perd sa valeur ; les lignes qui ne sont pas des affectations sont ignorées.
names_only() {
  awk '
    /^[[:space:]]*$/ { print; next }
    /^[[:space:]]*#[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=/ {
      sub(/=.*/, "="); print; next }
    /^[[:space:]]*#/ { print; next }
    match($0, /^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=/) {
      l = substr($0, 1, RLENGTH)
      sub(/^[[:space:]]*(export[[:space:]]+)?/, "", l)
      print l; next }
  '
}

# Noms des variables qui portent une valeur non vide (stdin), pour avertir.
names_with_value() {
  awk '
    match($0, /^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=/) {
      n = substr($0, 1, RLENGTH); v = substr($0, RLENGTH + 1)
      sub(/^[[:space:]]*(export[[:space:]]+)?/, "", n); sub(/=$/, "", n)
      if (v != "") print n }
  '
}

declare -A seen=()
exported=()

while IFS='|' read -r name src opts || [ -n "${name:-}" ]; do
  case "${name:-}" in ''|'#'*) continue ;; esac
  [[ "$name" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || fail "nom de stack invalide : $name"
  [ -z "${seen[$name]:-}" ] || fail "stack en double dans stacks.list : $name"
  seen[$name]=1
  [ -d "$src" ] || fail "$name : dossier introuvable ($src)"

  compose=""
  for f in "${COMPOSE_NAMES[@]}"; do
    if [ -f "$src/$f" ]; then compose="$f"; break; fi
  done
  [ -n "$compose" ] || fail "$name : aucun fichier compose dans $src"

  dest="$OUT/$name"
  mkdir -p "$dest"
  # Idempotence : on ne supprime que les fichiers que ce script génère.
  rm -f "$dest"/docker-compose.yml "$dest"/docker-compose.yaml \
        "$dest"/compose.yml "$dest"/compose.yaml \
        "$dest"/Dockerfile "$dest"/*.Dockerfile "$dest"/.env.example

  # 1. Compose : identifiants internes Dokploy remplacés par des variables.
  sed -E 's/^([[:space:]]*-[[:space:]]*)dokploy\.([a-z_]+)\.id=.*$/\1dokploy.\2.id=${DOKPLOY_\U\2_ID}/' \
    "$src/$compose" > "$dest/$compose"
  files="$compose"

  # 2. Dockerfile(s) à la racine du dossier, sauf option nodockerfile.
  if [[ ",${opts:-}," != *",nodockerfile,"* ]]; then
    for df in "$src"/Dockerfile "$src"/*.Dockerfile; do
      [ -f "$df" ] || continue
      cp "$df" "$dest/$(basename "$df")"
      files="$files, $(basename "$df")"
    done
  fi

  # 3. .env.example : jamais de valeur.
  tmp="$(mktemp)"
  if [ -f "$src/.env.example" ]; then
    # Existant sur le serveur : copié, puis valeurs retirées si besoin.
    withval="$(names_with_value < "$src/.env.example" | paste -sd, -)"
    [ -z "$withval" ] || warn "$name : .env.example du serveur contenait des valeurs (retirées de la copie) pour : $withval"
    names_only < "$src/.env.example" > "$tmp"
  elif [ -f "$src/.env" ]; then
    {
      echo "# Noms des variables attendues. Valeurs a renseigner dans l'interface Dokploy."
      names_only < "$src/.env"
    } > "$tmp"
  else
    warn "$name : ni .env ni .env.example, .env.example vide"
    echo "# Aucune variable" > "$tmp"
  fi
  # Variables introduites par la copie du compose (identifiants Dokploy).
  for v in $(grep -oE 'DOKPLOY_[A-Z_]+_ID' "$dest/$compose" | sort -u); do
    grep -qE "^${v}=" "$tmp" || echo "${v}=" >> "$tmp"
  done
  mv "$tmp" "$dest/.env.example"
  chmod 644 "$dest/.env.example"
  files="$files, .env.example"

  # Contrôle : aucune valeur dans le .env.example produit.
  if grep -nE '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=.+' "$dest/.env.example" >/dev/null; then
    names="$(names_with_value < "$dest/.env.example" | paste -sd, -)"
    fail "$name : le .env.example contient encore une valeur pour : $names"
  fi

  exported+=("$name")
  echo "OK  $name : $files"
done < "$LIST"

# Contrôles globaux : rien d'autre que les fichiers autorisés dans stacks/.
bad="$(find "$OUT" -type f \
  ! -name 'docker-compose.yml' ! -name 'docker-compose.yaml' \
  ! -name 'compose.yml' ! -name 'compose.yaml' \
  ! -name 'Dockerfile' ! -name '*.Dockerfile' ! -name '.env.example' | head -5)"
[ -z "$bad" ] || fail "fichiers non autorisés dans stacks/ : $bad"
[ -z "$(find "$OUT" -name '.env' -type f)" ] || fail "un .env réel est présent dans stacks/"

# Dossiers de stacks/ absents de la liste : signalés, jamais supprimés.
for d in "$OUT"/*/; do
  [ -d "$d" ] || continue
  n="$(basename "$d")"
  [ -n "${seen[$n]:-}" ] || warn "stacks/$n n'est plus dans stacks.list (laissé en place)"
done

echo "Export terminé : ${#exported[@]} stack(s). Aucun commit effectué."
