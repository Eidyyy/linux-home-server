# 02 — AdGuard Home (DNS Security & Filtragem na Rede)

Documentação da **Fase 3**: implementação nativa do **AdGuard Home** como resolvedor DNS principal da rede doméstica, com transporte criptografado via DoH, validação DNSSEC e medição empírica do impacto de blocklists em memória.

---

## 1. Arquitetura e Portas

- **Versão instalada:** `AdGuard Home v1.0.2` em `/opt/AdGuardHome` (`AdGuardHome.service` nativo via `systemd`, sem Docker).
- **DNS:** porta `53/udp` e `53/tcp` (acesso restrito pelo `ufw` exclusivamente à LAN `192.168.0.0/24` — evita criação de *Open Resolver* via IPv6 global).
- **Painel Web:** porta **`8080/tcp`** (em vez da porta `80`), reservando `80/443` livres para reverse proxy / HTTPS.
- **Distribuição na LAN:** configurado como **Primary DNS (`192.168.0.11`)** no servidor DHCP único da rede (TP-Link), sem DNS secundário público para impedir vazamento de consultas fora das regras de bloqueio.

---

## 2. Hardening & Segurança DNS (Blue Team)

- **Upstreams criptografados via DNS-over-HTTPS (DoH):**
  - `https://dns.quad9.net/dns-query` (bloqueio de domínios maliciosos/phishing na origem)
  - `https://security.cloudflare-dns.com/dns-query` (proteção contra malware)
  - Modo: **Consultas paralelas** (menor latência média respondendo pelo upstream mais rápido).
- **Bootstrap DNS:** `9.9.9.9` e `1.1.1.2`.
- **DNSSEC:** habilitado para validação criptográfica de respostas DNS.
- **Listas de bloqueio ativas (~230k+ regras somadas):**
  - AdGuard DNS filter + listas focadas em cibersegurança (Phishing Army, Online Malicious URL Blocklist), totalizando filtros de `15.820`, `64.937` e `150.057` regras carregados em memória.
- **Auditoria & Retenção:** retenção do registro de consultas ajustada de `90 dias` para **`7 dias`** (preservando SSD e RAM), mantendo IPs dos clientes locais visíveis para auditoria interna na LAN.

---

## 3. Métrica Empírica de RAM (Antes vs. Depois das Blocklists)

Um achado importante em hardware com 2 GB de RAM foi medir o impacto real de compilar e manter ~230 mil regras de filtragem em memória:

| Estado do `AdGuardHome.service` | RAM Residente | Pico Observado |
| :--- | :---: | :---: |
| Recém-instalado (sem blocklists extras) | **`22.6 MB`** | `23.1 MB` |
| Com ~230k+ regras de bloqueio/segurança | **`208.4 MB`** | `265.2 MB` *(durante compilação dos filtros)* |

Esse comportamento reforça a decisão de manter serviços nativos sem Docker: apenas o conjunto de blocklists já ocupa ~200 MB fixos, o que deixaria um host de 2 GB sob pressão constante caso houvesse overhead adicional de containers.

---

## 4. Validação Funcional

1. **Sockets ativos (`sudo ss -tulnp`):** confirmado somente `AdGuardHome` escutando em `*:53` (UDP/TCP) e `*:8080` (TCP), com a porta temporária de setup `3000` encerrada e removida do `ufw`.
2. **Resolução legítima:** `nslookup google.com 192.168.0.11` → resolução válida (IPv4 + IPv6).
3. **Bloqueio de rastreador/anúncio:** `nslookup doubleclick.net 192.168.0.11` → sinkhole confirmado (`0.0.0.0` e `::`).
