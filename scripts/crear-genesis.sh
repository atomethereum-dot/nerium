#!/usr/bin/env bash
# Crea todo lo que necesita una red NereumEVM nueva, en una carpeta «paquete»:
#
#   paquete/red/            config.yaml, genesis.json y genesis.ssz: van a TODOS los servidores
#   paquete/validadores/X/  claves de los validadores del servidor X: van SOLO a ese servidor
#   paquete/secreto/        semilla de los validadores y cartera del faucet: NO van a ningun
#                           servidor; se guardan fuera de linea
#
# Uso:
#   crear-genesis.sh [--salida DIR] [--servidores validador-1:2,validador-2:2]
#                    [--retraso-min 30] [--saldo-faucet 500000000] [--rapido]
#
# --servidores dice cuantos validadores lleva cada servidor validador.
# --retraso-min es el tiempo hasta el genesis: el que hace falta para copiar el
#   paquete y arrancar todos los servidores. Si se pasa, se vuelve a crear.
# --rapido usa una derivacion de claves mas ligera: SOLO para pruebas.
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${BIN:-$RAIZ/bin}"
SALIDA="$PWD/paquete"; SERVIDORES="validador-1:2,validador-2:2"; RETRASO=30; SALDO=500000000; RAPIDO=()
while [ $# -gt 0 ]; do
  case "$1" in
    --salida) SALIDA=$(realpath -m "$2"); shift 2;;
    --servidores) SERVIDORES=$2; shift 2;;
    --retraso-min) RETRASO=$2; shift 2;;
    --saldo-faucet) SALDO=$2; shift 2;;
    --rapido) RAPIDO=(--lightkdf); shift;;
    *) echo "opcion desconocida: $1" >&2; exit 2;;
  esac
done
CONFIG="$RAIZ/red/testnet/config.yaml"
CHAIN_ID=$(awk '/^DEPOSIT_CHAIN_ID:/{print $2}' "$CONFIG")
CADENA=$(awk -F"'" '/^CONFIG_NAME:/{print $2}' "$CONFIG")
[ -e "$SALIDA" ] && { echo "ya existe $SALIDA: borrala o elige otra --salida" >&2; exit 1; }
mkdir -p "$SALIDA"/{red,validadores,secreto} && chmod 700 "$SALIDA/secreto"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# 1 · cartera del faucet (ML-DSA-87): recibe el saldo inicial de la testnet
openssl rand -base64 24 > "$SALIDA/secreto/faucet-clave.txt"
"$BIN/qrlkey" generate --passwordfile "$SALIDA/secreto/faucet-clave.txt" "${RAPIDO[@]}" --json "$SALIDA/secreto/faucet.json" > /dev/null
FAUCET=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['address'])" "$SALIDA/secreto/faucet.json")
echo "· faucet: $FAUCET"

# 2 · claves de los validadores (ML-DSA-87), repartidas por servidor
TOTAL=0; IFS=',' read -ra SERV <<< "$SERVIDORES"
for s in "${SERV[@]}"; do TOTAL=$((TOTAL + ${s#*:})); done
openssl rand -base64 24 > "$T/clave-validadores.txt"
"$BIN/deposit" new-seed --num-validators "$TOTAL" --chain-name "$CADENA" --folder "$T/claves" \
  --keystore-password-file "$T/clave-validadores.txt" --execution-address "$FAUCET" "${RAPIDO[@]}" \
  < /dev/null > "$T/deposit.log" 2>&1
grep -E "seed|Mnemonic" "$T/deposit.log" > "$SALIDA/secreto/semilla-validadores.txt"
cp "$T/clave-validadores.txt" "$SALIDA/secreto/clave-validadores.txt"
i=0
for s in "${SERV[@]}"; do
  nombre=${s%%:*}; n=${s#*:}; d="$SALIDA/validadores/$nombre"; mkdir -p "$d"
  for _ in $(seq 1 "$n"); do cp "$T"/claves/keystore-m_*_"$i"_0-*.json "$d/"; i=$((i + 1)); done
  cp "$T/clave-validadores.txt" "$d/clave.txt"
  echo "· $nombre: $n validadores"
done

# 3 · genesis de ejecucion: contrato de depositos + saldo del faucet
"$BIN/qrysmctl" testnet generate-genesis --chain-config-file "$CONFIG" --num-validators "$TOTAL" \
  --gqrl-genesis-json-out "$T/base.json" --output-ssz "$T/base.ssz" > /dev/null 2>&1
python3 - "$T/base.json" "$T/plantilla.json" "$CHAIN_ID" "$FAUCET" "$SALDO" "$CONFIG" <<'EOF'
import json, sys
base, out, chain, faucet, saldo, config = sys.argv[1:]
g = json.load(open(base))
dep = [l.split()[1] for l in open(config) if l.startswith('DEPOSIT_CONTRACT_ADDRESS:')][0]
alloc = {k: v for k, v in g['alloc'].items() if k.lower() == dep.lower()}
assert alloc, 'el contrato de depositos no esta en el genesis base'
alloc[faucet] = {'balance': hex(int(saldo) * 10**18)}
g.update(alloc=alloc, config={'chainId': int(chain)}, baseFeePerGas=hex(10**9))
json.dump(g, open(out, 'w'), indent=1)
EOF

# 4 · genesis de consenso con los validadores reales
"$BIN/qrysmctl" testnet generate-genesis --chain-config-file "$CONFIG" --num-validators "$TOTAL" \
  --deposit-json-file "$(ls "$T"/claves/deposit_data-*.json)" --genesis-time-delay $((RETRASO * 60)) \
  --gqrl-genesis-json-in "$T/plantilla.json" --gqrl-genesis-json-out "$SALIDA/red/genesis.json" \
  --output-ssz "$SALIDA/red/genesis.ssz" > "$T/genesis.log" 2>&1 || { cat "$T/genesis.log"; exit 1; }
cp "$CONFIG" "$SALIDA/red/config.yaml"
HORA=$(python3 -c "import json,sys,datetime;t=int(json.load(open(sys.argv[1]))['timestamp'],16);print(t, datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime('%Y-%m-%d %H:%M UTC'))" "$SALIDA/red/genesis.json")
cat > "$SALIDA/LEEME.txt" <<EOF
Red NereumEVM (${CADENA}), chain ID ${CHAIN_ID}
Genesis: ${HORA#* } (unix ${HORA%% *}). Todos los servidores tienen que estar arrancados antes.
Validadores: ${TOTAL} (${SERVIDORES})
Faucet: ${FAUCET}

red/          -> a todos los servidores
validadores/X -> solo al servidor X
secreto/      -> a ningun servidor; guardalo fuera de linea
EOF
echo "· genesis: ${HORA#* }"
echo "listo: $SALIDA"
