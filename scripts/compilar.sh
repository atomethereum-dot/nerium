#!/usr/bin/env bash
# Compila NereumEVM.
#
# Baja el codigo de QRL en los commits fijados en versiones.env, le aplica los
# parches de parches/ y deja los programas en bin/:
#   gqrl          nodo de ejecucion (QRVM, transacciones firmadas con ML-DSA-87)
#   beacon-chain  nodo de consenso
#   validator     cliente validador (firma bloques y votos con ML-DSA-87)
#   qrysmctl      genera el genesis del consenso
#   deposit       crea las claves de los validadores
#   qrlkey        crea cuentas (carteras ML-DSA-87)
#   nereum-prueba prueba de humo de la red
#
# Hace falta Go 1.21 o mas nuevo instalado: la version exacta (versiones.env) la
# descarga el propio Go. Y un compilador de C (gcc).
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$RAIZ/versiones.env"
FUENTES="${FUENTES:-$RAIZ/fuentes}"
BIN="${BIN:-$RAIZ/bin}"
export GOTOOLCHAIN="go${GO_VERSION}"
mkdir -p "$FUENTES" "$BIN"

traer() {
  local repo=$1 dir=$2 commit=$3
  if [ ! -d "$FUENTES/$dir/.git" ]; then
    git init -q "$FUENTES/$dir"
    git -C "$FUENTES/$dir" remote add origin "https://github.com/theQRL/$repo"
  fi
  echo "· $dir @ ${commit:0:12}"
  git -C "$FUENTES/$dir" fetch -q --depth 1 origin "$commit"
  git -C "$FUENTES/$dir" checkout -q -f FETCH_HEAD
  git -C "$FUENTES/$dir" clean -qfdx
  for p in "$RAIZ"/parches/"$dir"/*.patch; do
    [ -e "$p" ] || continue
    echo "  parche $(basename "$p")"
    git -C "$FUENTES/$dir" apply "$p"
  done
}

traer go-zond go-qrl "$GO_QRL_COMMIT"
traer qrysm qrysm "$QRYSM_COMMIT"

echo "· compilando (la primera vez tarda unos minutos)"
(cd "$FUENTES/go-qrl" && for c in gqrl qrlkey nereum-prueba; do go build -o "$BIN/$c" "./cmd/$c"; done)
(cd "$FUENTES/qrysm" \
  && go build -o "$BIN/beacon-chain" ./cmd/beacon-chain \
  && go build -o "$BIN/validator" ./cmd/validator \
  && go build -o "$BIN/qrysmctl" ./cmd/qrysmctl \
  && go build -o "$BIN/deposit" ./cmd/staking-deposit-cli/deposit)
echo "listo: $(ls "$BIN" | tr '\n' ' ')"
