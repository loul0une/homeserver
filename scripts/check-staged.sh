#!/usr/bin/env bash
# Contrôle de l'étape 5, à lancer avant CHAQUE commit.
#
# 1. git add -A (index seulement), puis résumé (status + stat) ;
# 2. fichiers autorisés uniquement ;
# 3. aucune IP privée/Tailscale, aucun nom de machine Tailscale, aucune MAC ;
# 4. aucun motif de secret suivi d'une valeur (hors variables ${...}) ;
# 5. aucun .env.example avec une valeur ;
# 6. aucun secret en dur dans les blocs environment: des compose ;
# 7. gitleaks --staged s'il est installé (jamais installé par ce script).
#
# Si un contrôle échoue : git reset, lignes concernées affichées SANS les
# valeurs, code retour 1. Ne commite jamais et ne pousse jamais.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO" || exit 1
fail=0
problem() { echo "  X $*"; fail=1; }
ok()      { echo "[OK] $*"; }
section() { echo; echo "== $*"; }

IP_RE='\b(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]{1,3}(\.[0-9]{1,3})?\b'
MAC_RE='([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}'
TS_RE='ts\.net'
SECRET_RE='(password|passwd|secret|token|api[_-]?key|private[_-]?key)[A-Za-z0-9_.-]*["'"'"']?[[:space:]]*[=:][[:space:]]*["'"'"']?[^$[:space:]"'"'"'#]'
PRIVKEY_RE='BEGIN [A-Z ]*PRIVATE'
ALLOWED_RE='^(\.gitignore|README(\.(es|fr))?\.md|docs/.+\.md|docs/images/[^/]+\.(png|svg)|scripts/[^/]+\.sh|scripts/stacks\.list|(.+/)?(docker-compose(\.[^/]+)?\.ya?ml|compose\.ya?ml|Dockerfile|[^/]*\.Dockerfile|[^/]*\.env\.example|\.env\.example))$'

# Expansions sûres, neutralisées avant la recherche de secrets : ${X}, ${X:?message}
# et ${X:-} (défaut vide). Un défaut non vide (${X:-valeur}) reste visible.
SAFE_EXPANSION='s/\$\{[A-Za-z_][A-Za-z0-9_]*(:\?[^}]*|:-)?\}/${VAR}/g'

mask() { sed -E 's/^(.*[=:][[:space:]]*["'"'"']?).*$/\1<valeur masquée>/' | cut -c1-160; }

# Blocs environment: d'un compose (stdin) : affiche les clés à valeur littérale suspecte.
env_literals() {
  awk '
    /^[[:space:]]*environment:[[:space:]]*$/ { match($0, /^[[:space:]]*/); base = RLENGTH; inenv = 1; next }
    inenv {
      if ($0 ~ /^[[:space:]]*$/ || $0 ~ /^[[:space:]]*#/) next
      match($0, /^[[:space:]]*/); ind = RLENGTH
      if (ind <= base) { inenv = 0; next }
      line = $0; sub(/^[[:space:]]+/, "", line)
      lst = (line ~ /^-[[:space:]]/); if (lst) sub(/^-[[:space:]]+/, "", line)
      sep = (lst && index(line, "=") > 0) ? "=" : ":"
      p = index(line, sep); if (p == 0) next
      k = substr(line, 1, p - 1); v = substr(line, p + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); gsub(/["\047]/, "", k)
      if (v == "" || v ~ /^\$\{[A-Za-z_][A-Za-z0-9_]*(:\?[^}]*|:-)?\}$/ || v ~ /^\$[A-Za-z_][A-Za-z0-9_]*$/) next
      if (v ~ /^(0|1|true|false|yes|no)$/) next
      sens = (toupper(k) ~ /(PASS|SECRET|TOKEN|KEY|PRIVATE|CRED|AUTH)/)
      rnd  = (v ~ /^[A-Za-z0-9+\/=_-]{24,}$/)
      if (sens || rnd) print k
    }'
}

section "1. Indexation et résumé"
git add -A
git status --short
git diff --cached --stat
mapfile -t FILES < <(git diff --cached --name-only)
if [ "${#FILES[@]}" -eq 0 ]; then echo "Rien à commiter."; exit 0; fi

section "2. Fichiers autorisés uniquement"
bad=0
for f in "${FILES[@]}"; do
  if ! [[ "$f" =~ $ALLOWED_RE ]]; then problem "fichier non autorisé : $f"; bad=1; fi
done
[ "$bad" -eq 0 ] && ok "${#FILES[@]} fichier(s), tous autorisés"

section "3. IP privées / Tailscale, noms Tailscale, adresses MAC"
hit=0
for f in "${FILES[@]}"; do
  git cat-file -e ":$f" 2>/dev/null || continue
  out="$(git show ":$f" | grep -nE "$IP_RE|$TS_RE|$MAC_RE" | cut -c1-160 || true)"
  if [ -n "$out" ]; then hit=1; while IFS= read -r l; do problem "$f:$l"; done <<< "$out"; fi
done
[ "$hit" -eq 0 ] && ok "aucune IP, nom Tailscale ni MAC"

section "4. Motifs de secrets suivis d'une valeur (hors \${VARIABLE}, hors scripts)"
hit=0
for f in "${FILES[@]}"; do
  [[ "$f" == scripts/*.sh ]] && continue
  out="$(git show ":$f" | sed -E "$SAFE_EXPANSION" | grep -nEi "$SECRET_RE|$PRIVKEY_RE" \
        | grep -vEi '[=:][[:space:]]*["'"'"']?(0|1|true|false|yes|no)["'"'"']?[[:space:]]*$' | mask || true)"
  if [ -n "$out" ]; then hit=1; while IFS= read -r l; do problem "$f:$l"; done <<< "$out"; fi
done
[ "$hit" -eq 0 ] && ok "aucun motif de secret avec valeur"

section "5. .env.example sans aucune valeur"
hit=0; n=0
for f in "${FILES[@]}"; do
  [[ "$f" == *.env.example || "$f" == .env.example ]] || continue
  n=$((n+1))
  out="$(git show ":$f" | grep -nE '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=.+' \
        | sed -E 's/=.*/=<valeur masquée>/' || true)"
  if [ -n "$out" ]; then hit=1; while IFS= read -r l; do problem "$f:$l"; done <<< "$out"; fi
done
[ "$hit" -eq 0 ] && ok "$n fichier(s) .env.example, aucune valeur"

section "6. Secrets en dur dans environment: des compose"
hit=0; n=0
for f in "${FILES[@]}"; do
  case "$(basename "$f")" in docker-compose*.y*ml|compose.y*ml) ;; *) continue ;; esac
  n=$((n+1))
  keys="$(git show ":$f" | env_literals | sort -u || true)"
  if [ -n "$keys" ]; then hit=1; while IFS= read -r k; do problem "$f : $k a une valeur littérale (masquée)"; done <<< "$keys"; fi
done
[ "$hit" -eq 0 ] && ok "$n compose analysés, toutes les valeurs sensibles passent par \${VARIABLE}"

section "7. gitleaks"
if command -v gitleaks >/dev/null 2>&1; then
  if gitleaks protect --staged --redact >/dev/null 2>&1; then ok "gitleaks : rien"; else problem "gitleaks a signalé quelque chose (relancer à la main avec --redact)"; fi
else
  echo "[--] gitleaks non installé : ignoré (pas installé sans accord)"
fi

echo
if [ "$fail" -ne 0 ]; then
  git reset -q
  echo "ECHEC : index vidé (git reset). Rien n'est commité. Corriger puis relancer."
  exit 1
fi
echo "TOUS LES CONTRÔLES SONT OK. Index prêt, aucun commit effectué."
