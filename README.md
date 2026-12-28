# NereumEVM

La blockchain de Nereum, con seguridad post-cuántica: las cuentas y los
validadores firman con **ML-DSA-87**, el estándar de firma post-cuántica del NIST
(FIPS 204).

Parte del código abierto de **QRL**: `go-qrl` (ejecución) y `qrysm` (consenso),
en los commits fijados en [`versiones.env`](versiones.env). Este repositorio
guarda la configuración de la red, los cambios de Nereum (`parches/`) y lo
necesario para compilarla, probarla y montarla en servidores.

## Qué la hace post-cuántica

| Pieza | Firma | Tamaño |
|---|---|---|
| Transacciones de las cuentas | ML-DSA-87 (FIPS 204) | firma 4.627 bytes · clave pública 2.592 bytes |
| Bloques y votos de los validadores | ML-DSA-87 (FIPS 204) | igual |

Las firmas de curva elíptica de Bitcoin y Ethereum caen ante un ordenador
cuántico grande (algoritmo de Shor). Aquí no hay ninguna en el camino de una
transacción ni en el consenso. Las direcciones miden 64 bytes y empiezan por `Q`.

## Lo que cambia respecto a Ethereum

- **La máquina virtual es QRVM**, la variante de QRL de la EVM: palabras de 512 bits
  y otros códigos de instrucción. Los contratos se escriben en **Hyperion**, la
  variante de Solidity de QRL, y los de Ethereum hay que recompilarlos.
- **MetaMask no sirve**: firma con ECDSA. Hace falta una cartera que firme con
  ML-DSA-87.
- **El RPC usa `qrl_*`** donde Ethereum usa `eth_*` (`qrl_blockNumber`,
  `qrl_getBalance`, `qrl_sendRawTransaction`…).

## Testnet

| | |
|---|---|
| Chain ID | **637387** («NEREUM» en un teclado de teléfono, +1; el 637386 queda para la red principal) |
| Token de pruebas | tNRM (18 decimales, sin valor) |
| Bloque | uno cada 6 s |
| Época | 128 bloques (12,8 min) |
| Finalidad | unos 25-40 min |
| Validadores iniciales | 4 (dos servidores con dos cada uno) |

Configuración en [`red/testnet/config.yaml`](red/testnet/config.yaml).

## Probado

Con los scripts de este repositorio, en una red de tres nodos (dos validadores y
un nodo RPC público):

- los cuatro validadores producen bloques y los tres nodos siguen la misma cadena;
- una transferencia firmada con ML-DSA-87 entra y el saldo cambia en los tres nodos;
- se despliega un contrato y guarda su estado entre transacciones;
- una transacción con la firma alterada la rechaza la red
  (`invalid ML-DSA-87 signature`).

## Uso

```sh
./scripts/compilar.sh          # baja QRL, aplica parches/ y deja los programas en bin/
./scripts/red-local.sh         # red completa en esta máquina (3 nodos, 4 validadores)
./scripts/crear-genesis.sh     # genesis y claves para una red de verdad
```

Para montarla en servidores: [SERVIDORES.md](SERVIDORES.md).

`bin/nereum-prueba` hace la prueba de humo contra cualquier nodo: transferencia,
contrato y firma alterada.

## Lo que falta para la red principal

- **Auditoría de seguridad.** QRL marca su propio código como versión de prueba.
- **Cartera para los usuarios** que firme con ML-DSA-87 (extensión de navegador).
- **Explorador** de nereum.xyz leyendo la red de verdad en vez de la simulación.
- **Faucet** público de tNRM.
- **Motor de políticas de activos** en el protocolo, que describen el whitepaper
  y la web y que QRL no trae: hay que construirlo.
- **Qué pasa con el NRM de Ethereum** (ERC-20) cuando exista la red principal.

## Licencia

GPL-3.0, como el código de QRL del que parte ([LICENSE](LICENSE)). Los cambios de
Nereum están en [`parches/`](parches/) y cualquiera puede reconstruir los
programas con `scripts/compilar.sh`.
