# ============================================================
# PIA VPN (WireGuard) para RouterOS v7
# Región: us_florida
#
# ANTES DE EJECUTAR, EDITA EL BLOQUE "CONFIG LOCAL":
#   - AQUI_TU_USUARIO_PIA
#   - AQUI_TU_PASSWORD_PIA
#   - AQUI_TU_IP_PUBLICA_WAN
#   - AQUI_TU_GATEWAY_WAN
# ============================================================

# ---------------- CONFIG LOCAL (editar en tu router) ----------------
:local wanInterface       "ether1"
:local wanSourceAddress   "AQUI_TU_IP_PUBLICA_WAN"
:local wanGatewayAddress  "AQUI_TU_GATEWAY_WAN"
:local piaUsername        "AQUI_TU_USUARIO_PIA"
:local piaPassword        "AQUI_TU_PASSWORD_PIA"
# --------------------------------------------------------------------

:local interfaceName "vpn-pia-us-florida"
:local region "us_florida"
:local routingTable "vpn-routing"
:local pingAddress "1.1.1.1"
:local wanHealthAddress "8.8.4.4"
:local healthPingCount 1
:local vpnFailureThreshold 1
:local handshakeMaxAge 3m
:local serversFile "pia-servers.txt"
:local serversMaxAge 24h
:local verifyCertificate false
:local configureMasquerade true
:local configureMss true
:local mssValue 1360
:local mssComment "PIA VPN MSS Clamp"
:local recoveryDns "223.5.5.5,8.8.8.8"
:local forceRebuild false

:local healthCheckMethod "http"
:local healthCheckUrl "https://cp.cloudflare.com/generate_204"
:local quickRecoveryDelay 3s

:if (($piaUsername = "AQUI_TU_USUARIO_PIA") || ($piaPassword = "AQUI_TU_PASSWORD_PIA") || ($wanSourceAddress = "AQUI_TU_IP_PUBLICA_WAN") || ($wanGatewayAddress = "AQUI_TU_GATEWAY_WAN")) do={
    :log error "PIA VPN: debes editar el bloque CONFIG LOCAL antes de ejecutar (usuario, password, IP WAN y gateway)."
    :return ""
}

:global PIAGetHealthStatus do={
    :local wgInterface $1
    :local vpnTarget $2
    :local wanInterfaceName $3
    :local wanSourceAddressArg $4
    :local wanGatewayTarget $5
    :local wanTarget $6
    :local pingCount $7
    :local handshakeAge $8
    :local healthCheckMethod $9
    :local healthCheckUrl $10

    :local wanGatewayPing false
    :do {
        :local gatewayReceived [/ping address=$wanGatewayTarget interface=$wanInterfaceName src-address=$wanSourceAddressArg count=$pingCount]
        :if (([:typeof $gatewayReceived] = "num") && ($gatewayReceived > 0)) do={ :set wanGatewayPing true }
    } on-error={ :set wanGatewayPing false }

    :local wanInternetPing false
    :do {
        :local internetReceived [/ping address=$wanTarget interface=$wanInterfaceName src-address=$wanSourceAddressArg count=$pingCount]
        :if (([:typeof $internetReceived] = "num") && ($internetReceived > 0)) do={ :set wanInternetPing true }
    } on-error={ :set wanInternetPing false }

    :if (($wanGatewayPing = false) && ($wanInternetPing = false)) do={ :return "wan-down" }

    :local httpClient false
    :if ($healthCheckMethod = "http") do={
        :do {
            /tool fetch url=$healthCheckUrl mode=https http-method=head check-certificate=no
            :set httpClient true
        } on-error={ :set httpClient false }
        :if ($httpClient = false) do={
            :log warning ("PIA VPN: comprobación HTTP falló; se continúa con validación de túnel.")
        }
    }

    :local interfaceId [/interface wireguard find name=$wgInterface]
    :if ([:len $interfaceId] = 0) do={ :return "vpn-down" }

    :local interfaceRunning false
    :do {
        :set interfaceRunning [/interface wireguard get $interfaceId value-name=running]
    } on-error={ :set interfaceRunning false }

    :local peerId [/interface wireguard peers find interface=$wgInterface comment~"PIA VPN"]
    :local handshake "never"
    :if ([:len $peerId] > 0) do={
        :do { :set handshake [/interface wireguard peers get ($peerId->0) value-name=last-handshake] } on-error={ :set handshake "never" }
    }

    :local handshakeRecent false
    :if ([:typeof $handshake] = "time") do={
        :if ($handshake < $handshakeAge) do={ :set handshakeRecent true }
    }
    :if (($interfaceRunning = false) && ($handshakeRecent = false)) do={
        :return "vpn-down"
    }

    :if ($handshakeRecent) do={
        :return "healthy"
    }

    :local vpnPing false
    :do {
        :local received [/ping address=$vpnTarget interface=$wgInterface count=$pingCount]
        :if (([:typeof $received] = "num") && ($received > 0)) do={ :set vpnPing true }
    } on-error={ :set vpnPing false }
    :if ($vpnPing) do={ :return "healthy" }

    :local vpnRoutePing false
    :do {
        :local received [/ping address=$vpnTarget routing-table=$routingTable count=$pingCount]
        :if (([:typeof $received] = "num") && ($received > 0)) do={ :set vpnRoutePing true }
    } on-error={ :set vpnRoutePing false }
    :if ($vpnRoutePing) do={ :return "healthy" }

    :return "vpn-down"
}

:global PIAVPNRUNNING
:if ([:typeof $PIAVPNRUNNING] = "nothing") do={ :set PIAVPNRUNNING false }
:if ($PIAVPNRUNNING = true) do={
    :log warning "PIA VPN: ya hay una ejecución en curso; se omite este ciclo."
    :return ""
}
:set PIAVPNRUNNING true

:global PIAConsecutiveFailures
:if ([:typeof $PIAConsecutiveFailures] = "nothing") do={ :set PIAConsecutiveFailures 0 }
:local healthStatus [$PIAGetHealthStatus $interfaceName $pingAddress $wanInterface $wanSourceAddress $wanGatewayAddress $wanHealthAddress $healthPingCount $handshakeMaxAge $healthCheckMethod $healthCheckUrl]
:local piaConfigurationComplete true
:local configuredInterface [/interface wireguard find name=$interfaceName]
:local configuredPeer [/interface wireguard peers find interface=$interfaceName comment~"PIA VPN"]
:local configuredAddress [/ip address find interface=$interfaceName comment="PIA VPN Address"]
:local configuredBlackhole [/ip route find routing-table=$routingTable comment=("VPN blackhole%" . $interfaceName)]
:local configuredGateway [/ip route find routing-table=$routingTable comment=("VPN%" . $interfaceName)]
:if (([:len $configuredInterface] = 0) || ([:len $configuredPeer] = 0) || ([:len $configuredAddress] = 0) || ([:len $configuredBlackhole] = 0) || ([:len $configuredGateway] = 0)) do={
    :set piaConfigurationComplete false
}
:if ($forceRebuild) do={
    :set piaConfigurationComplete false
    :log warning "PIA VPN: forceRebuild=true; se forzará la reconstrucción en esta ejecución."
}
:if (!$piaConfigurationComplete) do={
    :if ($healthStatus = "wan-down") do={
        :log warning "PIA VPN: no existe una configuración completa, pero la WAN no está disponible; se reintentará en el siguiente ciclo."
        :set PIAConsecutiveFailures 0
        :set PIAVPNRUNNING false
        :return ""
    }
    :set PIAConsecutiveFailures $vpnFailureThreshold
    :log warning "PIA VPN: configuración ausente o incompleta; se iniciará la creación inmediatamente."
}
:if (($healthStatus = "healthy") && $piaConfigurationComplete) do={
    :set PIAConsecutiveFailures 0
    :log info "PIA VPN: todo está bien; túnel operativo y sin cambios necesarios."
    :set PIAVPNRUNNING false
    :return ""
}
:if ($healthStatus = "wan-down") do={
    :log warning ("PIA VPN: WAN no responde por " . $wanInterface . " usando " . $wanSourceAddress . "; no se reconstruye el túnel.")
    :set PIAConsecutiveFailures 0
    :set PIAVPNRUNNING false
    :return ""
}

:set PIAConsecutiveFailures ($PIAConsecutiveFailures + 1)
:if ($PIAConsecutiveFailures < $vpnFailureThreshold) do={
    :log warning ("PIA VPN: fallo de salud " . $PIAConsecutiveFailures . "/" . $vpnFailureThreshold . "; se espera antes de reconstruir.")
    :set PIAVPNRUNNING false
    :return ""
}
:log warning ("PIA VPN: " . $PIAConsecutiveFailures . " fallos consecutivos; se reconstruirá el túnel.")

:local currentPeerIds [/interface wireguard peers find interface=$interfaceName comment~"PIA VPN"]
:if ([:len $currentPeerIds] > 0) do={
    :local currentPeer ($currentPeerIds->0)
    :log warning "PIA VPN: intentando recuperación rápida del peer existente."
    :do {
        /interface wireguard peers disable $currentPeer
        :delay $quickRecoveryDelay
        /interface wireguard peers enable $currentPeer
        :delay $quickRecoveryDelay
        :local quickHealth [$PIAGetHealthStatus $interfaceName $pingAddress $wanInterface $wanSourceAddress $wanGatewayAddress $wanHealthAddress $healthPingCount $handshakeMaxAge $healthCheckMethod $healthCheckUrl]
        :if ($quickHealth = "healthy") do={
            :set PIAConsecutiveFailures 0
            :log info "PIA VPN: recuperación rápida completada; no se reconstruyó el peer."
            :set PIAVPNRUNNING false
            :return ""
        }
        :log warning ("PIA VPN: recuperación rápida sin salud suficiente (" . $quickHealth . "); se hará reconstrucción completa.")
    } on-error={
        :log warning ("PIA VPN: recuperación rápida falló; se hará reconstrucción completa. " . $message)
    }
}

:local originalDns [/ip dns get servers]
/ip dns set servers=$recoveryDns
:log info ("PIA VPN: usando DNS de recuperación " . $recoveryDns)

:do {
    :local peerName "PIA Florida Primary"
    :local peerComment "PIA VPN Florida Primary"

    :local fileExists false
    :do {
        :if ([:len [/file find name=$serversFile]] > 0) do={ :set fileExists true }
    } on-error={ :set fileExists false }

    :if (!$fileExists) do={
        :log info "PIA VPN: descargando lista de servidores desde serverlist.piaservers.net."
        :do {
            /tool fetch url="https://serverlist.piaservers.net/vpninfo/servers/v7" mode=https \
                dst-path=$serversFile src-address=$wanSourceAddress check-certificate=no
            :delay 1s
            :log info "PIA VPN: lista de servidores descargada."
        } on-error={
            :log warning "PIA VPN: error descargando lista de servidores; se reintentará en el siguiente ciclo."
            :set PIAVPNRUNNING false
            :return ""
        }
    }

    :local serversAge 0s
    :local updateServers false
    :do {
        :local modified [/file get $serversFile value-name=last-modified]
        :local now ([:totime [/system/clock/get date]] + [:totime [/system/clock/get time]])
        :set serversAge ($now - [:totime $modified])
        :if ($serversAge > $serversMaxAge) do={ :set updateServers true }
    } on-error={ :set updateServers true }

    :if ($updateServers) do={
        :log info "PIA VPN: actualizando lista de servidores desde serverlist.piaservers.net."
        :do {
            /tool fetch url="https://serverlist.piaservers.net/vpninfo/servers/v7" mode=https \
                dst-path=$serversFile src-address=$wanSourceAddress check-certificate=no
            :delay 1s
            :log info "PIA VPN: lista de servidores actualizada."
        } on-error={
            :log warning "PIA VPN: error actualizando lista de servidores; se reintentará en el siguiente ciclo."
            :set PIAVPNRUNNING false
            :return ""
        }
    }

    :log info "PIA VPN: analizando lista de servidores."
    :local fileSize [/file get $serversFile size]
    :if ($fileSize < 1000) do={ :error ("La lista de servidores está vacía o incompleta (" . $fileSize . " bytes)") }
    :log info ("PIA VPN: lista descargada; tamaño " . $fileSize . " bytes.")
    :local json ""
    :local position 0
    :local chunkSize 4096
    :while ($position < $fileSize) do={
        :local chunk ($fileSize - $position)
        :if ($chunk > $chunkSize) do={ :set chunk $chunkSize }
        :set json ($json . ([/file read file=$serversFile offset=$position chunk-size=$chunk as-value]->"data"))
        :set position ($position + $chunk)
    }
    :log info "PIA VPN: contenido de la lista leído; deserializando JSON."
    :local servers [:deserialize from=json value=$json]
    :log info "PIA VPN: lista analizada; buscando región us_florida."

    :local regionData false
    :foreach key,value in=($servers->"regions") do={
        :if (($value->"id") = $region) do={ :set regionData $value }
    }
    :if ($regionData = false) do={ :error ("No existe la región PIA: " . $region) }

    :local wireguardServer (($regionData->"servers"->"wg")->0)
    :local wireguardPort (($servers->"groups"->"wg"->0->"ports")->0)
    :if ([:typeof $wireguardServer] = "nothing") do={ :error "La región no tiene servidor WireGuard" }

    :local tokenResult [/tool fetch \
        url="https://www.privateinternetaccess.com/api/client/v2/token" mode=https \
        check-certificate=yes http-method=post \
        http-data=("username=" . [:convert to=url $piaUsername] . "&password=" . [:convert to=url $piaPassword]) \
        http-header-field="Content-Type: application/x-www-form-urlencoded" \
        as-value output=user]
    :log info "PIA VPN: respuesta de autenticación recibida."
    :if (($tokenResult->"status") != "finished") do={ :error "PIA no devolvió el token" }
    :local tokenJson [:deserialize from=json ($tokenResult->"data")]
    :local token ($tokenJson->"token")
    :if (([:typeof $token] != "str") || ([:len $token] = 0)) do={ :error "La respuesta de PIA no contiene un token válido" }

    :local existing [/interface wireguard find name=$interfaceName]
    :if ([:len $existing] = 0) do={ /interface wireguard add name=$interfaceName }
    :local publicKey [/interface wireguard get [find name=$interfaceName] value-name=public-key]

    :local dnsName ($wireguardServer->"cn")
    :local dnsExisting [/ip dns static find name=$dnsName]
    :if ([:len $dnsExisting] = 0) do={
        /ip dns static add name=$dnsName address=($wireguardServer->"ip") comment="PIA VPN temporal"
    } else={
        /ip dns static set $dnsExisting address=($wireguardServer->"ip") comment="PIA VPN temporal"
    }
    :delay 1s

    :local encodedToken [:convert to=url $token]
    :local encodedKey [:convert to=url $publicKey]
    :local keyUrl ((((("https://" . $dnsName) . ":") . $wireguardPort) . "/addKey?pt=") . $encodedToken . "&pubkey=" . $encodedKey)
    :local certificateMode "no"
    :if ($verifyCertificate) do={ :set certificateMode "yes" }
    :local keyResult [/tool fetch url=$keyUrl mode=https check-certificate=$certificateMode http-method=get as-value output=user]
    :log info "PIA VPN: respuesta de registro de clave recibida."
    :if (($keyResult->"status") != "finished") do={ :error "PIA no pudo registrar la clave WireGuard" }
    :local keyJson [:deserialize from=json ($keyResult->"data")]
    :if (($keyJson->"status") != "OK") do={ :error ("PIA rechazó la clave: " . ($keyJson->"message")) }

    :set token ""
    :set tokenJson ""
    :set tokenResult ""
    /ip dns static remove [find comment="PIA VPN temporal"]

:local piaPeers [/interface wireguard peers find interface=$interfaceName comment~"PIA VPN"]
:if ([:len $piaPeers] > 0) do={
    :local primaryPeer ($piaPeers->0)
    /interface wireguard peers set $primaryPeer \
        name=$peerName \
        endpoint-address=($keyJson->"server_ip") endpoint-port=$wireguardPort \
        allowed-address=0.0.0.0/0 public-key=($keyJson->"server_key") \
        persistent-keepalive=25s disabled=no comment=$peerComment
    :foreach oldPeer in=$piaPeers do={
        :if ($oldPeer != $primaryPeer) do={ /interface wireguard peers remove $oldPeer }
    }
} else={
    /interface wireguard peers add interface=$interfaceName \
        name=$peerName \
        endpoint-address=($keyJson->"server_ip") endpoint-port=$wireguardPort \
        allowed-address=0.0.0.0/0 public-key=($keyJson->"server_key") \
        persistent-keepalive=25s comment=$peerComment
}

    /ip address remove [find interface=$interfaceName]
    /ip address remove [find comment="PIA VPN Address"]
    /ip address add interface=$interfaceName address=($keyJson->"peer_ip") \
        network=($keyJson->"server_vip") comment="PIA VPN Address"

    :local table [/routing table find name=$routingTable]
    :if ([:len $table] = 0) do={ /routing table add name=$routingTable fib }
    /ip route remove [find routing-table=$routingTable dst-address=0.0.0.0/0]
    /ip route add blackhole dst-address=0.0.0.0/0 routing-table=$routingTable \
        distance=100 comment=("VPN blackhole%" . $interfaceName)
    /ip route add dst-address=0.0.0.0/0 gateway=(($keyJson->"server_vip") . "%" . $interfaceName) \
        check-gateway=ping distance=1 routing-table=$routingTable comment=("VPN%" . $interfaceName)

    :if ($configureMasquerade) do={
        /ip firewall nat remove [find chain=srcnat comment="PIA VPN: Masquerade outgoing traffic"]
        /ip firewall nat add chain=srcnat action=masquerade out-interface=$interfaceName \
            comment="PIA VPN: Masquerade outgoing traffic"
    }

    :if ($configureMss) do={
        /ip firewall mangle remove [find chain=forward comment=$mssComment]
        /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn in-interface=$interfaceName \
            action=change-mss new-mss=$mssValue comment=$mssComment
        /ip firewall mangle add chain=forward protocol=tcp tcp-flags=syn out-interface=$interfaceName \
            action=change-mss new-mss=$mssValue comment=$mssComment
    }

    :delay 1s
    :log info "PIA VPN: peer, dirección, ruta y NAT configurados; probando el túnel."
    :local received [/ping interface=$interfaceName address=$pingAddress count=3]
    :if (([:typeof $received] != "num") || ($received = 0)) do={
        :error "El túnel se configuró, pero no responde al ping de comprobación"
    }
    :set PIAConsecutiveFailures 0
    :log info ("PIA VPN: conexión operativa en " . $interfaceName)
} on-error={
    /ip dns static remove [find comment="PIA VPN temporal"]
    :log error ("PIA VPN: error durante la configuración; se reintentará en el siguiente ciclo. " . $message)
}

/ip dns set originalDns=$originalDns
/ip dns set servers=$originalDns
:log info "PIA VPN: DNS originales restaurados."
:set PIAVPNRUNNING false
