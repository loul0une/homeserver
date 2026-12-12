#!/usr/bin/env bash
# Export de la configuration des stacks vers <depot>/stacks/<stack>/
#
# - copie le compose (et le Dockerfile sauf option "nodockerfile") ;
# - SUPPRIME les labels dokploy.* DANS LA COPIE (et le bloc labels: s'il devient vide) ;
# - génère .env.example avec UNIQUEMENT les variables référencées par ${...}
#   dans le compose copié, sans aucune valeur ;
# - ne lit aucun .env et ne copie JAMAIS de .env, données, volumes, bases,
#   certificats ou clés.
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

# Supprime les labels dokploy.* (forme liste "- dokploy.x=v" ou map "dokploy.x: v").
# Si un bloc labels: ne contient plus rien, la clé labels: est supprimée aussi.
strip_dokploy_labels() {
  awk '
    function flush() {
      if (inl) {
        if (nk > 0) printf "%s\n%s", hold, buf
        inl = 0; hold = ""; buf = ""; nk = 0
      }
    }
    {
      line = $0
      if (inl) {
        if (line ~ /^[[:space:]]*$/) { buf = buf line "\n"; next }
        match(line, /^[[:space:]]*/); ind = RLENGTH
        isitem = (line ~ /^[[:space:]]*-[[:space:]]/)
        if (ind > lbase || (ind == lbase && isitem)) {
          if (line ~ /^[[:space:]]*-[[:space:]]*["\047]?dokploy\./) next
          if (line ~ /^[[:space:]]*["\047]?dokploy\.[^:]*:/) next
          buf = buf line "\n"; nk++; next
        }
        flush()
      }
      if (line ~ /^[[:space:]]*labels:[[:space:]]*$/) {
        inl = 1; hold = line; match(line, /^[[:space:]]*/); lbase = RLENGTH
        buf = ""; nk = 0; next
      }
      print line
    }
    END { flush() }
  '
}

# Noms des variables référencées par ${NOM...} (stdin), dans l'ordre d'apparition.
# Les "$${...}" (échappement d'un $ littéral) sont ignorés.
referenced_vars() {
  grep -oE '(^|[^$])\$\{[A-Za-z_][A-Za-z0-9_]*' | sed -E 's/^.*\$\{//' | awk '!seen[$0]++' || true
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

  # 1. Compose : labels dokploy.* supprimés dans la copie.
  strip_dokploy_labels < "$src/$compose" > "$dest/$compose"
  if grep -q 'dokploy\.' "$dest/$compose"; then
    fail "$name : il reste une référence dokploy.* dans la copie du compose"
  fi
  files="$compose"

  # 2. Dockerfile(s) à la racine du dossier, sauf option nodockerfile.
  if [[ ",${opts:-}," != *",nodockerfile,"* ]]; then
    for df in "$src"/Dockerfile "$src"/*.Dockerfile; do
      [ -f "$df" ] || continue
      cp "$df" "$dest/$(basename "$df")"
      files="$files, $(basename "$df")"
    done
  fi

  # 3. .env.example : uniquement les variables référencées par ${...}, jamais de valeur.
  nvars=0
  : > "$dest/.env.example"
  while IFS= read -r v; do
    [ -n "$v" ] || continue
    echo "${v}=" >> "$dest/.env.example"
    nvars=$((nvars+1))
  done < <(referenced_vars < "$dest/$compose")
  chmod 644 "$dest/.env.example"
  files="$files, .env.example ($nvars variable(s))"

  # Contrôle : aucune valeur dans le .env.example produit.
  if grep -qE '=.' "$dest/.env.example"; then
    fail "$name : le .env.example contient une valeur"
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
