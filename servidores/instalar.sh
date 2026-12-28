#!/usr/bin/env bash
# Instala un nodo NereumEVM en un servidor Ubuntu 24.04 (como root).
#
#   instalar.sh --rol primero   --nombre validador-1 --paquete /root/paquete --ip IP
#   instalar.sh --rol validador --nombre validador-2 --paquete /root/paquete --ip IP \
#               --arranque-qnode "qnode://…" --arranque-beacon "/ip4/…/p2p/…"
#   instalar.sh --rol rpc       --nombre rpc         --paquete /root/paquete --ip IP \
#               --arranque-qnode "qnode://…" --arranque-beacon "/ip4/…/p2p/…" --dominio rpc.nereum.xyz
#
# primero    primer validador: arranca sin nadie a quien conectarse e imprime sus
#            direcciones para los demas
# validador  validador que se conecta al primero
# rpc        nodo publico sin validadores: lo que usan el explorador, las carteras y
#            la dapp, servido por HTTPS en --dominio (Caddy saca el certificado solo)
#
# El paquete sale de scripts/crear-genesis.sh. A cada servidor se le copia
# paquete/red y, si es validador, paquete/validadores/<su nombre>. paquete/secreto
# no se copia nunca a un servidor.
set -euo pipefail
ROL=""; NOMBRE=""; PAQUETE=""; IP=""; QNODE=""; BEACON=""; DOMINIO=""; FEE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --rol) ROL=$2; shift 2;;
    --nombre) NOMBRE=$2; shift 2;;
    --paquete) PAQUETE=$(realpath "$2"); shift 2;;
    --ip) IP=$2; shift 2;;
    --arranque-qnode) QNODE=$2; shift 2;;
    --arranque-beacon) BEACON=$2; shift 2;;
    --dominio) DOMINIO=$2; shift 2;;
    --fee) FEE=$2; shift 2;;
    *) echo "opcion desconocida: $1" >&2; exit 2;;
  esac
done
case "$ROL" in primero|validador|rpc) ;; *) echo "--rol primero|validador|rpc" >&2; exit 2;; esac
: "${NOMBRE:?falta --nombre}" "${PAQUETE:?falta --paquete}" "${IP:?falta --ip (IP publica del servidor)}"
[ "$ROL" = primero ] || [ -n "$QNODE" ] || { echo "falta --arranque-qnode (lo imprime el primero)" >&2; exit 2; }
[ "$ROL" != rpc ] || [ -n "$DOMINIO" ] || { echo "el rol rpc necesita --dominio" >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "ejecutalo como root" >&2; exit 1; }
REPO="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$PAQUETE/red/genesis.ssz" ] || { echo "no encuentro $PAQUETE/red/genesis.ssz" >&2; exit 1; }
if [ "$ROL" != rpc ] && [ ! -d "$PAQUETE/validadores/$NOMBRE" ]; then
  echo "no encuentro $PAQUETE/validadores/$NOMBRE" >&2; exit 1
fi
[ -n "$FEE" ] || FEE=$(awk '/^Faucet:/{print $2}' "$PAQUETE/LEEME.txt" 2>/dev/null || true)

echo "· paquetes del sistema"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q git build-essential curl jq ufw python3 openssl golang-go
[ "$ROL" = rpc ] && apt-get install -y -q caddy

echo "· usuario y carpetas"
id nereum >/dev/null 2>&1 || useradd --system --home-dir /var/lib/nereum --shell /usr/sbin/nologin nereum
install -d -o nereum -g nereum -m 750 /var/lib/nereum
install -d -m 755 /etc/nereum /etc/nereum/red
install -m 644 "$PAQUETE"/red/{config.yaml,genesis.json,genesis.ssz} /etc/nereum/red/

echo "· compilando NereumEVM (unos minutos)"
BIN=/opt/nereumevm/bin FUENTES=/opt/nereumevm/fuentes "$REPO/scripts/compilar.sh"
install -d /opt/nereumevm/scripts && install -m 755 "$REPO/scripts/nodo.sh" /opt/nereumevm/scripts/

CHAIN_ID=$(awk '/^DEPOSIT_CHAIN_ID:/{print $2}' /etc/nereum/red/config.yaml)
cat > /etc/nereum/nodo.env <<EOF
BIN=/opt/nereumevm/bin
DATOS=/var/lib/nereum
RED=/etc/nereum/red
CHAIN_ID=$CHAIN_ID
IP_PUBLICA=$IP
CORS='https://nereum.xyz,https://www.nereum.xyz'
FEE=$FEE
ARRANQUE_QNODE='$QNODE'
ARRANQUE_BEACON='$BEACON'
MIN_PEERS=$([ "$ROL" = primero ] && echo 0 || echo 1)
CARTERA=/var/lib/nereum/cartera
CARTERA_CLAVE=/etc/nereum/validador-clave.txt
EOF
chmod 644 /etc/nereum/nodo.env

if [ "$ROL" != rpc ]; then
  echo "· claves de los validadores de $NOMBRE"
  install -m 640 -g nereum "$PAQUETE/validadores/$NOMBRE/clave.txt" /etc/nereum/validador-clave.txt
  T=$(mktemp -d); cp "$PAQUETE/validadores/$NOMBRE"/keystore-*.json "$T/"; chown -R nereum "$T"
  sudo -u nereum /opt/nereumevm/bin/validator accounts import --accept-terms-of-use \
    --keys-dir "$T" --wallet-dir /var/lib/nereum/cartera \
    --wallet-password-file /etc/nereum/validador-clave.txt \
    --account-password-file /etc/nereum/validador-clave.txt
  rm -rf "$T"
fi

echo "· servicios"
PIEZAS="gqrl beacon"; [ "$ROL" != rpc ] && PIEZAS="$PIEZAS validator"
for p in $PIEZAS; do
  sed "s/@PIEZA@/$p/g" "$REPO/servidores/systemd/nereum.service" > "/etc/systemd/system/nereum-$p.service"
done
[ -f /etc/systemd/system/nereum-beacon.service ] && sed -i 's/^After=.*/After=network-online.target nereum-gqrl.service/' /etc/systemd/system/nereum-beacon.service
[ -f /etc/systemd/system/nereum-validator.service ] && sed -i 's/^After=.*/After=network-online.target nereum-beacon.service/' /etc/systemd/system/nereum-validator.service

echo "· cortafuegos"
ufw allow OpenSSH >/dev/null
ufw allow 30303/tcp >/dev/null; ufw allow 30303/udp >/dev/null   # gqrl p2p
ufw allow 13000/tcp >/dev/null; ufw allow 12000/udp >/dev/null   # beacon p2p
if [ "$ROL" = rpc ]; then
  ufw allow 80/tcp >/dev/null; ufw allow 443/tcp >/dev/null
  sed "s/@DOMINIO@/$DOMINIO/g" "$REPO/servidores/Caddyfile" > /etc/caddy/Caddyfile
  systemctl restart caddy
fi
ufw --force enable >/dev/null

systemctl daemon-reload
for p in $PIEZAS; do systemctl enable --now "nereum-$p"; done
echo "· esperando a que arranque…"; sleep 20
echo
echo "Direcciones de este nodo (las necesitan los demas servidores):"
LOG_GQRL="" /opt/nereumevm/scripts/nodo.sh identidad /etc/nereum/nodo.env || true
echo
echo "Estado: systemctl status nereum-gqrl nereum-beacon$([ "$ROL" != rpc ] && echo ' nereum-validator')"
echo "Registros: journalctl -fu nereum-beacon"
