#!/usr/bin/env bash
# Arranca una pieza de un nodo NereumEVM con la configuracion de un archivo .env.
#
#   nodo.sh gqrl      <archivo.env>   nodo de ejecucion
#   nodo.sh beacon    <archivo.env>   nodo de consenso
#   nodo.sh validator <archivo.env>   cliente validador (solo en servidores validadores)
#   nodo.sh identidad <archivo.env>   imprime las direcciones de este nodo para los demas
#
# Lo usan igual los servicios de systemd de los servidores y la red local de
# pruebas (scripts/red-local.sh): lo que se prueba en local es lo que corre en
# produccion. Las variables estan explicadas en servidores/nodo.env.ejemplo.
set -euo pipefail
PIEZA=${1:?uso: nodo.sh gqrl|beacon|validator|identidad archivo.env}
ENV=${2:?falta el archivo .env}
# shellcheck source=/dev/null
source "$ENV"

: "${BIN:?}" "${DATOS:?}" "${RED:?}" "${CHAIN_ID:?}" "${IP_PUBLICA:?}"
GQRL_P2P=${GQRL_P2P:-30303}; GQRL_HTTP=${GQRL_HTTP:-8545}; GQRL_HTTP_ADDR=${GQRL_HTTP_ADDR:-127.0.0.1}
GQRL_WS=${GQRL_WS:-8546}; GQRL_AUTH=${GQRL_AUTH:-8551}; CORS=${CORS:-https://nereum.xyz}
BEACON_RPC=${BEACON_RPC:-4000}; BEACON_API=${BEACON_API:-3500}; BEACON_TCP=${BEACON_TCP:-13000}
BEACON_UDP=${BEACON_UDP:-12000}; BEACON_METRICAS=${BEACON_METRICAS:-8080}
VALIDADOR_RPC=${VALIDADOR_RPC:-7000}; VALIDADOR_API=${VALIDADOR_API:-7500}
MIN_PEERS=${MIN_PEERS:-1}
mkdir -p "$DATOS"
[ -s "$DATOS/jwt.hex" ] || { openssl rand -hex 32 > "$DATOS/jwt.hex"; chmod 600 "$DATOS/jwt.hex"; }

case "$PIEZA" in
gqrl)
  # la primera vez se crea la cadena a partir del genesis de la red
  if [ ! -d "$DATOS/gqrl/gqrl/chaindata" ]; then
    "$BIN/gqrl" init --datadir "$DATOS/gqrl" "$RED/genesis.json"
  fi
  # identidad fija del nodo: los demas lo encuentran siempre en la misma direccion
  [ -s "$DATOS/gqrl-nodekey" ] || { openssl rand -hex 32 > "$DATOS/gqrl-nodekey"; chmod 600 "$DATOS/gqrl-nodekey"; }
  ARR=(); [ -n "${ARRANQUE_QNODE:-}" ] && ARR=(--bootnodes "$ARRANQUE_QNODE")
  exec "$BIN/gqrl" --datadir "$DATOS/gqrl" --networkid "$CHAIN_ID" \
    --nodekey "$DATOS/gqrl-nodekey" --port "$GQRL_P2P" --nat "extip:$IP_PUBLICA" "${ARR[@]}" \
    --http --http.addr "$GQRL_HTTP_ADDR" --http.port "$GQRL_HTTP" --http.api qrl,net,web3 \
    --http.corsdomain "$CORS" --http.vhosts '*' \
    --ws --ws.addr "$GQRL_HTTP_ADDR" --ws.port "$GQRL_WS" --ws.api qrl,net,web3 --ws.origins "$CORS" \
    --authrpc.addr 127.0.0.1 --authrpc.port "$GQRL_AUTH" --authrpc.jwtsecret "$DATOS/jwt.hex" \
    --syncmode full --ipcdisable ${GQRL_EXTRA:-}
  ;;
beacon)
  PEERS=(); IFS=',' read -ra L <<< "${ARRANQUE_BEACON:-}"
  for p in "${L[@]}"; do [ -n "$p" ] && PEERS+=(--peer "$p"); done
  IFS=',' read -ra L <<< "${ARRANQUE_ENR:-}"
  for e in "${L[@]}"; do [ -n "$e" ] && PEERS+=(--bootstrap-node "$e"); done
  FEE_ARG=(); [ -n "${FEE:-}" ] && FEE_ARG=(--suggested-fee-recipient "$FEE")
  exec "$BIN/beacon-chain" --datadir "$DATOS/beacon" --accept-terms-of-use \
    --genesis-state "$RED/genesis.ssz" --chain-config-file "$RED/config.yaml" \
    --execution-endpoint "http://127.0.0.1:$GQRL_AUTH" --jwt-secret "$DATOS/jwt.hex" \
    --p2p-host-ip "$IP_PUBLICA" --p2p-tcp-port "$BEACON_TCP" --p2p-udp-port "$BEACON_UDP" \
    --rpc-port "$BEACON_RPC" --grpc-gateway-port "$BEACON_API" --monitoring-port "$BEACON_METRICAS" \
    --min-sync-peers "$MIN_PEERS" "${PEERS[@]}" "${FEE_ARG[@]}" ${BEACON_EXTRA:-}
  ;;
validator)
  : "${CARTERA:?falta CARTERA (carpeta de la cartera de validadores)}"
  : "${CARTERA_CLAVE:?falta CARTERA_CLAVE (archivo con su contrasena)}"
  FEE_ARG=(); [ -n "${FEE:-}" ] && FEE_ARG=(--suggested-fee-recipient "$FEE")
  exec "$BIN/validator" --datadir "$DATOS/validador" --accept-terms-of-use \
    --wallet-dir "$CARTERA" --wallet-password-file "$CARTERA_CLAVE" \
    --chain-config-file "$RED/config.yaml" --beacon-rpc-provider "127.0.0.1:$BEACON_RPC" \
    --rpc-port "$VALIDADOR_RPC" --grpc-gateway-port "$VALIDADOR_API" --disable-monitoring \
    --graffiti "NereumEVM" "${FEE_ARG[@]}" ${VALIDADOR_EXTRA:-}
  ;;
identidad)
  # qnode del nodo de ejecucion (lo escribe gqrl en su registro al arrancar)
  if [ -s "$DATOS/gqrl-nodekey" ]; then
    LOG=${LOG_GQRL:-}
    if [ -n "$LOG" ] && [ -f "$LOG" ]; then
      grep -oE 'self="?qnode://[^" ]+' "$LOG" | tail -1 | sed 's/self="\{0,1\}//'
    else
      journalctl -u nereum-gqrl --no-pager 2>/dev/null | grep -oE 'self="?qnode://[^" ]+' | tail -1 | sed 's/self="\{0,1\}//'
    fi
  fi
  # direccion p2p del nodo de consenso
  curl -s "http://127.0.0.1:$BEACON_API/qrl/v1/node/identity" | python3 -c '
import json,sys
d=json.load(sys.stdin).get("data") or {}
for a in d.get("p2p_addresses",[]): print(a)
if d.get("enr"): print(d["enr"])'
  ;;
*) echo "pieza desconocida: $PIEZA" >&2; exit 2 ;;
esac
