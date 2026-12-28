# Montar la testnet en servidores

## Qué alquilar

Tres servidores, mejor en dos proveedores o dos zonas distintas para que una
caída no pare la red:

| Servidor | Papel | Mínimo |
|---|---|---|
| `validador-1` | primer validador (2 validadores) | Ubuntu 24.04 LTS · 4 vCPU · 16 GB RAM · 200 GB NVMe · IPv4 fija |
| `validador-2` | segundo validador (2 validadores) | igual |
| `rpc` | nodo público: explorador, carteras y dapp | igual |

Sirve cualquier proveedor con servidores así (Hetzner Cloud, DigitalOcean, Vultr,
Google Cloud, AWS…); Hetzner suele ser de los más económicos.

En el proveedor del dominio **nereum.xyz**, un registro **A** para
**rpc.nereum.xyz** con la IP del servidor `rpc`.

## Paso 1 · Genesis y claves (una sola vez)

En tu ordenador o en `validador-1`:

```sh
git clone -b nereumevm https://github.com/atomethereum-dot/nerium nereumevm
cd nereumevm
./scripts/compilar.sh
./scripts/crear-genesis.sh --salida paquete --retraso-min 60
```

`--retraso-min 60` deja una hora hasta el genesis para el paso 2. Si se pasa la
hora, se borra `paquete` y se vuelve a crear.

**`paquete/secreto/` no va a ningún servidor.** Tiene la semilla de los
validadores y la cartera del faucet: guárdalo fuera de línea.

## Paso 2 · Copiar el paquete

A cada servidor solo lo suyo, conservando las carpetas:

```sh
tar -C paquete -czf - red LEEME.txt validadores/validador-1 | ssh root@IP_VALIDADOR_1 'mkdir -p paquete && tar -C paquete -xzf -'
tar -C paquete -czf - red LEEME.txt validadores/validador-2 | ssh root@IP_VALIDADOR_2 'mkdir -p paquete && tar -C paquete -xzf -'
tar -C paquete -czf - red LEEME.txt                         | ssh root@IP_RPC         'mkdir -p paquete && tar -C paquete -xzf -'
```

## Paso 3 · Instalar

En cada servidor, como root, con el repositorio clonado:

```sh
# validador-1, el primero
./servidores/instalar.sh --rol primero --nombre validador-1 --paquete ~/paquete --ip IP_VALIDADOR_1
```

Al terminar imprime dos direcciones, una `qnode://…` y una `/ip4/…/p2p/…`: las
necesitan los otros dos.

```sh
# validador-2
./servidores/instalar.sh --rol validador --nombre validador-2 --paquete ~/paquete --ip IP_VALIDADOR_2 \
  --arranque-qnode "qnode://…" --arranque-beacon "/ip4/…/p2p/…"

# rpc
./servidores/instalar.sh --rol rpc --nombre rpc --paquete ~/paquete --ip IP_RPC \
  --arranque-qnode "qnode://…" --arranque-beacon "/ip4/…/p2p/…" --dominio rpc.nereum.xyz
```

## Paso 4 · Comprobar

```sh
curl -s https://rpc.nereum.xyz -H 'content-type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"qrl_blockNumber","params":[]}'
```

Y la prueba completa desde cualquier máquina con `bin/` compilado:

```sh
bin/nereum-prueba --rpc https://rpc.nereum.xyz --cartera paquete/secreto/faucet.json \
  --clave-archivo paquete/secreto/faucet-clave.txt --destino Q…
```

## Día a día

- Estado: `systemctl status nereum-gqrl nereum-beacon nereum-validator`
- Registros: `journalctl -fu nereum-beacon`
- **Nunca** arranques las mismas claves de validador en dos servidores a la vez:
  la red lo castiga (slashing) y los expulsa.
- Copia de seguridad: `/var/lib/nereum/cartera` y `/etc/nereum` de cada validador.
