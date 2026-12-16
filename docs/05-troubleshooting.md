# 05 — Troubleshooting Real (Problemas Diagnosticados e Resolvidos)

Registro de incidentes reais encontrados durante a construção e operação do `homesrv`, com causa raiz e resolução aplicada.

---

## 1. Conflito de Dois Servidores DHCP na Mesma Sub-rede (`192.168.0.0/24`)

- **Sintoma:** mesmo após criar a reserva DHCP de `192.168.0.11` no roteador TP-Link, o `homesrv` recebeu `192.168.0.10`, causando *timeout* no SSH para `.11` e aviso de alteração de *host key* (`REMOTE HOST IDENTIFICATION HAS CHANGED`) ao testar `.10`.
- **Diagnóstico:** inspeção da topologia revelou **dois servidores DHCP ativos simultaneamente** no mesmo domínio de broadcast Layer 2:
  - Modem da operadora (Claro): `192.168.0.1`, pool DHCP `192.168.0.10–.254`.
  - Roteador TP-Link (em modo Access Point): pool DHCP `192.168.0.100–.249` + reserva `.11`.
  - Ocorria uma **corrida de DHCP (*DHCP Race*)**: quem respondesse primeiro ao *DHCP Discover* vencia, ignorando a reserva e impedindo a propagação confiável do DNS do AdGuard Home.
- **Resolução:** desativado o servidor DHCP no modem da operadora, centralizando 100% do DHCP (reservas de IP e distribuição do DNS do AdGuard) exclusivamente no TP-Link (com `Default Gateway: 192.168.0.1`). Após renovação de lease, o `homesrv` assumiu imediatamente `192.168.0.11`.

---

## 2. ICMP Ping sob Hardening `NoNewPrivileges=true`

- **Contexto:** ao aplicar hardening em `uptime-kuma.service` com `NoNewPrivileges=true` e usuário sem privilégios (`uptimekuma`), binários `ping` tradicionais que dependem do bit `setuid root` costumam falhar em distribuições mais antigas.
- **Validação:** no Debian 13 (Trixie), os monitores ICMP (`Gateway LAN` e `Internet Quad9`) funcionaram nativamente sob `NoNewPrivileges=true` graças ao suporte do kernel a *unprivileged ICMP sockets* (`net.ipv4.ping_group_range`), sem necessidade de relaxar o hardening nem conceder `CAP_NET_RAW`.

---

## 3. Proteção contra Exposição de IPv6 Global (Open Resolver & SSH)

- **Contexto:** a interface de rede do servidor recebe endereço IPv6 global roteável diretamente da operadora (`2804:xxxx:...`). Sem firewall restritivo, serviços escutando em `*:22` e `*:53` ficariam expostos à internet via IPv6.
- **Resolução:** política `default deny incoming` no `ufw` + liberação explícita apenas da faixa IPv4 privada `192.168.0.0/24` (e `443/tcp` exclusivamente na interface `tailscale0`), bloqueando qualquer tráfego não solicitado no IPv6 público.
