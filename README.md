# PIA VPN WireGuard para RouterOS v7

![RouterOS](https://img.shields.io/badge/RouterOS-v7-blue)
![WireGuard](https://img.shields.io/badge/WireGuard-native-green)
![License](https://img.shields.io/badge/license-MIT-yellow)
![Region](https://img.shields.io/badge/region-us__florida-orange)

Script automatizado para **RouterOS v7** que configura, mantiene y recupera un túnel **WireGuard** hacia **PIA VPN** (Private Internet Access), usando la región `us_florida`.

Diseñado pensando en usuarios desde **Cuba** que necesitan una conexión estable para gaming y streaming, con recuperación automática ante caídas del túnel.

## Características

- WireGuard nativo de RouterOS v7 (más rápido que OpenVPN)
- Healthcheck multi-capa: ping WAN, ping VPN, handshake reciente y verificación HTTP
- Recuperación rápida: reintenta el peer existente antes de reconstruir todo
- Reconstrucción automática si el túnel no responde
- Failover DNS durante la configuración
- Lista de servidores PIA descargada y cacheada (24h)
- Tabla de enrutamiento dedicada (`vpn-routing`)
- NAT + MSS Clamp configurables
- Placeholders seguros: el script no se ejecuta si no editaste las credenciales
- Logs claros en `/log print`

## Requisitos

| Componente | Versión / Detalle |
|---|---|
| RouterOS | v7.x (WireGuard nativo) |
| Cuenta PIA | Activa (usuario + password) |
| Router | MikroTik con acceso a terminal |
| WAN | Interfaz con IP pública o CGNAT |

## Instalación rápida

### 1. Edita el bloque `CONFIG LOCAL`

Al inicio del script encontrarás:

```routeros
# ---------------- CONFIG LOCAL (editar en tu router) ----------------
:local wanInterface       "ether1"
:local wanSourceAddress   "AQUI_TU_IP_PUBLICA_WAN"
:local wanGatewayAddress  "AQUI_TU_GATEWAY_WAN"
:local piaUsername        "AQUI_TU_USUARIO_PIA"
:local piaPassword        "AQUI_TU_PASSWORD_PIA"
# --------------------------------------------------------------------
