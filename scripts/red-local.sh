#!/usr/bin/env bash
# Levanta en una sola maquina una red NereumEVM completa que imita la de los
# servidores: dos validadores con dos validadores cada uno y un nodo RPC, cada
# uno con sus puertos y con nodo.sh, igual que en produccion.
#
#   red-local.sh            crea la red en ./red-local y la arranca
#   red-local.sh --parar    la para
#
# RPC del nodo publico: http://127.0.0.1:18565
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN:-$RAIZ/bin}"; DIR="$PWD/red-local"; S="$RAIZ/scripts/nodo.sh"
if [ "${1:-}" = --parar ]; then
  pkill -f "nodo.sh .* $DIR/" 2>/dev/null || true
  pkill -f "$DIR/srv-" 2>/dev/null || true
  echo "parada"; exit 0
fi
[ -e "$DIR" ] && { echo "ya existe $DIR: usa --parar y borrala para empezar de cero" >&2; exit 1; }
mkdir -p "$DIR" && cd "$DIR"
BIN="$BIN" "$RAIZ/scripts/crear-genesis.sh" --salida paquete --retraso-min 1 --rapido
IP=$(hostname -I 2>/dev/null | awk '{print $1}'); IP=${IP:-127.0.0.1}
FEE=$(awk '/^Faucet:/{print $2}' paquete/LEEME.txt)
env_de() { # nombre desplazamiento
  cat > "$1.env" <<EOF
BIN=$BIN
DATOS=$DIR/srv-$1
RED=$DIR/paquete/red
CHAIN_ID=$(awk '/^DEPOSIT_CHAIN_ID:/{print $2}' paquete/red/config.yaml)
IP_PUBLICA=$IP
CORS='*'
GQRL_P2P=$((31303+$2)); GQRL_HTTP=$((18545+$2)); GQRL_WS=$((18546+$2)); GQRL_AUTH=$((18551+$2))
BEACON_RPC=$((14000+$2)); BEACON_API=$((13500+$2)); BEACON_TCP=$((14100+$2)); BEACON_UDP=$((14200+$2)); BEACON_METRICAS=$((18080+$2))
VALIDADOR_RPC=$((17000+$2)); VALIDADOR_API=$((17500+$2))
MIN_PEERS=0
FEE=$FEE
CARTERA=$DIR/srv-$1/cartera
CARTERA_CLAVE=$DIR/paquete/validadores/$1/clave.txt
LOG_GQRL=$DIR/srv-$1/gqrl.log
EOF
}
env_de validador-1 0; env_de validador-2 10; env_de rpc 20
for n in validador-1 validador-2; do
  mkdir -p "srv-$n"
  "$BIN/validator" accounts import --accept-terms-of-use --keys-dir "paquete/validadores/$n" \
    --wallet-dir "srv-$n/cartera" --wallet-password-file "paquete/validadores/$n/clave.txt" \
    --account-password-file "paquete/validadores/$n/clave.txt" > "srv-$n/importar.log" 2>&1
done
arrancar() { mkdir -p "srv-$1"; nohup "$S" "$2" "$1.env" > "srv-$1/$2.log" 2>&1 & }
arrancar validador-1 gqrl; sleep 5; arrancar validador-1 beacon; sleep 10; arrancar validador-1 validator; sleep 3
ID=$("$S" identidad validador-1.env)
for n in validador-2 rpc; do
  { echo "ARRANQUE_QNODE='$(echo "$ID" | grep qnode)'"; echo "ARRANQUE_BEACON='$(echo "$ID" | grep /p2p/ | head -1)'"; } >> "$n.env"
  arrancar "$n" gqrl
done
sleep 5; arrancar validador-2 beacon; arrancar rpc beacon; sleep 10; arrancar validador-2 validator
echo "red arrancada en $DIR · RPC publico: http://127.0.0.1:18565"
echo "prueba: $BIN/nereum-prueba --rpc http://127.0.0.1:18565 --cartera $DIR/paquete/secreto/faucet.json --clave-archivo $DIR/paquete/secreto/faucet-clave.txt --destino <direccion Q…>"
