# HomeLab — Servidor Linux 24/7 Hardened em Hardware Legado (LG X140)

![Debian](https://img.shields.io/badge/OS-Debian%2013%20Trixie%20Headless-A81D33?logo=debian&logoColor=white)
![Architecture](https://img.shields.io/badge/Arch-x86__64%20(Atom%20N470)-0071C5?logo=intel&logoColor=white)
![RAM](https://img.shields.io/badge/RAM%20Used-619%20MiB%20%2F%201.9%20GiB-2EA44F)
![Swap](https://img.shields.io/badge/Swap-0%20B%20Used-2EA44F)
![Security](https://img.shields.io/badge/Focus-Blue%20Team%20%7C%20Hardening%20%7C%20Zero%20Trust-0A66C2)

Projeto prático de infraestrutura e cibersegurança (**Blue Team / Linux Hardening / Zero Trust**) transformando um notebook de **2010** (**LG X140**, Intel Atom N470 single-core, **2 GB DDR2**, TDP 6,5 W) em um **Home Server 24/7** rodando **4 serviços críticos nativos via `systemd`** — sem Docker, com **zero portas abertas na internet pública** e consumindo apenas **619 MiB de RAM** (`0 B` de swap).

---

## Arquitetura da Rede e Serviços

```mermaid
flowchart LR
    subgraph LAN["Rede Local (192.168.0.0/24)"]
        CLIENTS["Dispositivos da Casa\n(PCs, Celulares, IoT)"]
        ROUTER["TP-Link (DHCP Server)\nReserva 192.168.0.11\nDNS -> 192.168.0.11"]
    end

    subgraph HOMESRV["homesrv — LG X140 (Debian 13 Headless | 192.168.0.11)"]
        UFW["UFW Firewall\nDefault Deny Incoming\nLAN + tailscale0:443"]
        AGH["AdGuard Home\n:53 DNS | :8080 UI\nDoH + DNSSEC (~230k regras)"]
        KUMA["Uptime Kuma\n:3001 UI | SQLite\n5/5 Monitores + Gmail TLS"]
        VW["Vaultwarden (Rust)\n127.0.0.1:8000 (Loopback)\nSQLite + Backup AES-256"]
        TS["Tailscale (tailscaled)\nWireGuard Mesh VPN\ntailscale serve -> :443 HTTPS"]
        HC["healthchecks-ping.timer\nDead Man's Switch (5 min)"]
    end

    subgraph EXT["Serviços Externos (Somente Saída)"]
        DOH["Quad9 + Cloudflare\nDNS-over-HTTPS (DoH)"]
        GMAIL["Gmail SMTP\n465 TLS (App Password)"]
        HCIO["Healthchecks.io\nAlerta Queda de Energia/ISP"]
        MOBILE["PC / Celular Fora de Casa\nvia Tailnet Privada"]
    end

    CLIENTS -->|"DNS :53"| UFW
    ROUTER -.->|"DHCP + DNS LAN"| CLIENTS
    UFW --> AGH
    UFW --> KUMA
    AGH -->|"DoH Criptografado"| DOH
    KUMA -->|"Healthchecks Locais"| AGH
    KUMA -->|"GET /alive"| VW
    KUMA -->|"Alertas"| GMAIL
    HC -->|"Heartbeat HTTPS"| HCIO
    MOBILE -->|"WireGuard HTTPS :443"| TS
    TS -->|"Proxy Local"| VW
```

---

## Hardware & Restrições Reais

| Componente | Especificação | Impacto nas Decisões |
| :--- | :--- | :--- |
| **Equipamento** | Notebook LG X140 (2010, chipset Intel NM10, BIOS Legacy MBR) | Operação 24/7 com tampa fechada e consumo elétrico mínimo (~6,5 W TDP) |
| **CPU** | Intel Atom N470 @ 1.83 GHz (1 core / 2 threads, `amd64` baseline, sem AVX/AES-NI) | Priorização de binários nativos leves, `lz4` no `zram` e zero compilação pesada no host |
| **Memória** | 2 GB DDR2 (2× 1 GB PC2-6400S, `1.9 GiB` utilizáveis) | **Sem Docker**: economia direta de ~150–300 MB fixos + isolamento granular via `systemd` |
| **Armazenamento** | SSD Kingston 120 GB (`ext4` em `/` + swap `/dev/sda5` 2 GB) | Banco SQLite em todos os serviços (sem daemons MariaDB/PostgreSQL) |
| **Rede** | Ethernet `enp1s0` com DHCP Reservation (`192.168.0.11/24`) | IP fixo centralizado no servidor DHCP único da LAN |

### O Hardware na Prática (Antes da Migração)

O notebook estava parado rodando **Windows 7**, equipado com um **SSD Kingston de 120 GB** e **dois pentes de 1 GB DDR2**:

| Antes — LG X140 com Windows 7 | Especificações (Atom N470 + 2 GB RAM) | Interior — SSD Kingston 120 GB + 2× 1 GB DDR2 |
| :---: | :---: | :---: |
| ![LG X140 rodando Windows 7](assets/lg-x140-windows7-antes.jpg) | ![Tela de sistema do Windows 7 no LG X140](assets/lg-x140-specs-windows7.jpg) | ![Interior do LG X140 mostrando SSD Kingston 120 GB e dois pentes de 1 GB de RAM](assets/lg-x140-hardware-interno.jpg) |

---

## Decisões Arquiteturais (Trade-offs)

1. **Debian 13.8.0 (Trixie) `amd64` Headless (`netinst`):** sem ambiente gráfico, apenas `SSH server` e utilitários essenciais — reduz superfície de ataque e consumo de memória em idle (`312 MiB` pós-boot).
2. **Serviços nativos via `systemd` em vez de Docker:** em 2 GB de RAM single-core, o stack do Docker (`dockerd` + `containerd` + bridges) consumiria memória preciosa sem necessidade. Com `systemd`, aplicamos sandboxing forte (`ProtectSystem=strict`, `NoNewPrivileges`, `MemoryMax`, usuários dedicados sem shell) com overhead quase nulo.
3. **`zram` com algoritmo `lz4` (981 MB, prioridade `100`):** escolhido em vez de `zstd` pelo menor custo de CPU no Atom single-core, mantendo o swap em SSD (`/dev/sda5`, prioridade `-2`) apenas como última linha de defesa.
4. **Vaultwarden nativo extraído via `skopeo` (sem Docker e sem compilar Rust):** o Bitwarden oficial exige ~2–4 GB de RAM; o Vaultwarden (Rust + SQLite) foi extraído da imagem oficial Debian (`docker.io/vaultwarden/server:latest`) com `skopeo` + `jq` + `tar` no SSD (preservando o `tmpfs` `/tmp` em RAM) e roda consumindo **`8.7 MB` de RAM**.
5. **Acesso remoto Zero Trust via Tailscale (`tailscale serve`):** **zero portas abertas no roteador** (imune a scanners na internet pública e funcional mesmo atrás de CGNAT), com certificados TLS/HTTPS Let's Encrypt automáticos para clientes Bitwarden (que exigem WebCrypto/HTTPS) e sem precisar instalar Nginx ou Caddy.
6. **Observabilidade interna + externa (*Dead Man's Switch*):** o Uptime Kuma monitora a saúde local (`5/5` serviços UP), enquanto o **Healthchecks.io** via `systemd timer` garante alerta por e-mail mesmo quando falta energia elétrica ou internet em casa (cenário em que o servidor local não consegue avisar que caiu).

---

## Métricas Reais Coletadas em Produção

Todos os 4 serviços rodando simultaneamente em **24/7** (`free -h` e `systemctl status`):

| Métrica / Serviço | Consumo Real | Pico Observado | Limite / Observação |
| :--- | :---: | :---: | :--- |
| **RAM Total do Sistema** | **`619 MiB` / `1.9 GiB`** | — | **`1.3 GiB` disponíveis** |
| **Uso de Swap (`zram` + SSD)** | **`0 B`** | `256 KiB` | `2.9 GiB` livres |
| **`AdGuardHome.service`** | `208.6 MB` | `265.2 MB` | `22.6 MB` sem blocklists → `208.4 MB` com ~230k regras |
| **`uptime-kuma.service`** | `131.3 MB` | `152.1 MB` | Nativo sem PM2 + SQLite (`MemoryMax=450M`) |
| **`tailscaled.service`** | `37.0 MB` | `40.2 MB` | VPN WireGuard + proxy HTTPS `tailscale serve` |
| **`vaultwarden.service`** | **`8.7 MB`** | `9.2 MB` | Rust + SQLite (`MemoryMax=250M`), loopback only |
| **`healthchecks-ping.timer`** | `0 MB` | — | `Type=oneshot` a cada 5 min |
| **`vaultwarden-backup.timer`** | `0 MB` | — | `Type=oneshot` diário às `03:30` (AES-256 + retenção 14d) |

---

## Postura de Segurança & Firewall (`ufw`)

Política padrão: **`default deny incoming`**, **`default allow outgoing`**, `logging: on (low)`. Essencial porque a operadora entrega **IPv6 global roteável** na interface — o firewall impede exposição acidental de SSH ou criação de um *Open DNS Resolver* na internet.

| Porta / Protocolo | Origem Permitida | Serviço |
| :--- | :--- | :--- |
| `22/tcp` | `192.168.0.0/24` | OpenSSH hardened (`ed25519` only, sem `root`, sem senha, `MaxAuthTries 3`) |
| `53/udp` e `53/tcp` | `192.168.0.0/24` | AdGuard Home DNS (DoH Quad9 + Cloudflare, DNSSEC) |
| `8080/tcp` | `192.168.0.0/24` | Painel Web do AdGuard Home |
| `3001/tcp` | `192.168.0.0/24` | Painel Web do Uptime Kuma |
| `443/tcp` (`tailscale0`) | Somente Tailnet (`tailscale0`, IPv4/IPv6) | Vaultwarden via `tailscale serve` (HTTPS válido, zero portas públicas) |
| `127.0.0.1:8000` | Loopback apenas | Backend Vaultwarden (inacessível via HTTP na LAN/WAN) |

**Controles adicionais aplicados:**
- **Higiene de segredos:** arquivos de ambiente e chaves em `/etc/homesrv/` com `chmod 600` (`root:root`), nunca expostos em units `systemd` públicas nem em argumentos de linha de comando (`ps aux`).
- **Hardening de aplicação no Vaultwarden:** `/admin` desabilitado (sem `ADMIN_TOKEN`), `SIGNUPS_ALLOWED=false`, `INVITATIONS_ALLOWED=false`, `SHOW_PASSWORD_HINT=false`, 2FA TOTP ativado na conta.
- **Backup criptografado e testado:** cópia atômica a quente (`sqlite3 .backup`, segura em modo WAL) + chaves RSA empacotadas em fluxo direto para `openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt`, com teste de restauração validado (`tar -tzvf -`).

---

## Documentação Detalhada

| Documento | Conteúdo |
| :--- | :--- |
| [01 — Base, Memória e Hardening](docs/01-base-hardening.md) | Hardware, Debian 13 Headless, `zram` (`lz4`), tampa fechada, SSH `ed25519`, `ufw` e rede LAN |
| [02 — AdGuard Home (DNS Security)](docs/02-adguard-home.md) | Instalação nativa, DoH (Quad9 + Cloudflare), DNSSEC, blocklists e análise empírica de RAM |
| [03 — Observabilidade (Uptime Kuma + Healthchecks.io)](docs/03-observabilidade.md) | Uptime Kuma nativo sem PM2, hardening `systemd`, alertas Gmail TLS e *Dead Man's Switch* |
| [04 — Vaultwarden + Tailscale Zero Trust](docs/04-vaultwarden-tailscale.md) | Extração via `skopeo`, sandboxing `systemd`, `tailscale serve` HTTPS e backup criptografado AES-256 |
| [05 — Troubleshooting Real](docs/05-troubleshooting.md) | Problemas reais diagnosticados e resolvidos (DHCP duplo na LAN, unprivileged ICMP ping, proteção IPv6) |
| [Templates de Configuração (`configs/`)](configs/) | Units `systemd`, scripts de backup e arquivos de hardening sanitizados prontos para referência |
| [Registro Técnico Consolidado](docs/registro-fases.md) | Linha do tempo completa e métricas coletadas por fase |

---

## Estrutura do Repositório

```text
.
├── README.md
├── .gitignore
├── assets/
│   ├── lg-x140-hardware-interno.jpg
│   ├── lg-x140-specs-windows7.jpg
│   └── lg-x140-windows7-antes.jpg
├── configs/
│   ├── healthchecks-ping.timer
│   ├── lid.conf
│   ├── sshd-hardening.conf
│   ├── vaultwarden-backup.service
│   ├── vaultwarden-backup.sh
│   ├── vaultwarden-backup.timer
│   ├── vaultwarden.env.example
│   └── vaultwarden.service
└── docs/
    ├── 01-base-hardening.md
    ├── 02-adguard-home.md
    ├── 03-observabilidade.md
    ├── 04-vaultwarden-tailscale.md
    ├── 05-troubleshooting.md
    └── registro-fases.md
```
