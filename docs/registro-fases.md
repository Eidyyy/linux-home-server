# Registro Técnico de Construção — Home Server 24/7 (`homesrv`)

Documento consolidado com métricas reais, versões, decisões arquiteturais e validações técnicas das Fases 0 a 5.

## 1. Hardware & Ambiente
- **Hardware reutilizado:** Notebook **LG X140** (2010, chipset Intel NM10, BIOS Legacy MBR)
- **CPU:** Intel Atom N470 @ 1.83 GHz — 1 core / 2 threads (Hyper-Threading), arquitetura `x86-64` baseline (`amd64`, até `SSSE3`, sem `AVX` / `AES-NI`), **TDP 6,5 W**
- **Memória:** 2 GB DDR2 (2× 1 GB PC2-6400S, `1.9 GiB` utilizáveis)
- **Armazenamento:** SSD Kingston 120 GB (`ext4` em `/` + partição swap `/dev/sda5` de 2 GB)
- **Rede:** Ethernet `enp1s0` (Realtek `RTL8102e/RTL8103e`, driver `r8169`) com DHCP Reservation no roteador TP-Link em `192.168.0.11/24` (servidor DHCP único na LAN, com DNS primário apontando para o AdGuard Home)
- **Hostname / Usuário:** `homesrv` / `sysadmin` (com `sudo`; login direto de `root` desabilitado)

## 2. Decisões Arquiteturais (Trade-offs)
1. **Debian 13.8.0 (Trixie) `amd64` Headless (`netinst`):** sem ambiente gráfico, apenas `SSH server` + `standard system utilities` — reduz superfície de ataque e consumo de RAM.
2. **Serviços nativos via `systemd` (sem Docker):** com 2 GB de RAM e CPU single-core, o stack do Docker (`dockerd` + `containerd` + bridges) consumiria ~150–300 MB fixos e adicionaria overhead de CPU/I/O desnecessário. Nativo permite hardening granular no `systemd` com overhead mínimo.
3. **`zram` com algoritmo `lz4` (em vez de `zstd`):** criado `/dev/zram0` de `981 MB` com prioridade `100` (acima do swap em SSD `/dev/sda5` prio `-2`) + `vm.swappiness=100` e `vm.page-cluster=0`. Escolhido `lz4` pelo menor custo de CPU no Atom N470 single-core.
4. **Painel Web do AdGuard Home na porta `8080` (em vez da `80`):** preserva portas `80/443` livres para reverse proxy HTTPS.
5. **Firewall `ufw` restrito à LAN (`192.168.0.0/24`) com política `default deny incoming`:** crítico porque a interface recebe IPv6 global roteável da operadora — impede exposição de SSH e criação de *Open Resolver* DNS (porta 53).

## 3. Linha do Tempo & Métricas Reais Coletadas

### Fase 0 & Fase 1 — Validação de Hardware e Instalação Limpa
- Gravada ISO `debian-13.8.0-amd64-netinst.iso` em pendrive 16 GB via Rufus 4.16 (MBR / BIOS).
- Instalação headless (`non-free-firmware` nativo no Debian 13), particionamento guiado no SSD Kingston 120 GB, sem senha de root (usuário `sysadmin` no grupo `sudo`), apenas SSH + utilitários padrão.

### Fase 2 — Pós-instalação 24/7, Memória e Hardening
- Updates completos (`apt full-upgrade`) + `unattended-upgrades` habilitado.
- Drop-in `/etc/systemd/logind.conf.d/lid.conf` (`HandleLidSwitch=ignore`, `HandleLidSwitchExternalPower=ignore`, `HandleLidSwitchDocked=ignore`) para operar 24/7 com tampa fechada.
- **Métrica pós-reboot (idle):** `312 MiB` usados / `1.6 GiB` disponíveis; `/dev/zram0` `981M` (prio `100`) + `/dev/sda5` `2G` (prio `-2`).
- Chave SSH `ed25519` configurada para `sysadmin@192.168.0.11`.
- Hardening OpenSSH em `/etc/ssh/sshd_config.d/00-hardening.conf` (*first-match wins*): `PermitRootLogin no`, `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `PubkeyAuthentication yes`, `MaxAuthTries 3`, `AllowUsers sysadmin`. Validado via `sshd -t` e `sshd -T`.
- Firewall `ufw` ativado (`default deny incoming`, `default allow outgoing`, `Logging: on (low)`, `22/tcp ALLOW IN 192.168.0.0/24`).

### Fase 3 — AdGuard Home (Concluída e Validada)
- Instalado `AdGuard Home v1.0.2` nativamente em `/opt/AdGuardHome` como `AdGuardHome.service` (`enabled`, `active (running)`).
- **Configuração Blue Team aplicada:**
  - Painel Web na porta `8080/tcp` e DNS na porta `53/udp` + `53/tcp` (protegido pelo `ufw` apenas para `192.168.0.0/24`), atuando como DNS primário da LAN via DHCP do TP-Link.
  - Upstreams criptografados via DoH: `https://dns.quad9.net/dns-query` + `https://security.cloudflare-dns.com/dns-query`, modo *Consultas paralelas*, **DNSSEC** ativado, bootstrap `9.9.9.9` e `1.1.1.2`.
  - Listas de bloqueio ativas (~230k+ regras somadas: AdGuard DNS filter + listas de bloqueio e segurança como Phishing Army / Online Malicious URL Blocklist; filtros de `15.820`, `64.937` e `150.057` regras carregados).
  - Retenção do registro de consultas ajustada de `90 dias` para `7 dias` (IPs de clientes sem anonimização para auditoria interna).
- **Métrica empírica de RAM (antes vs. depois das blocklists):**
  - Sem blocklists extras (pós-instalação): `22.6 MB` (pico `23.1 MB`).
  - Após carregar ~230k+ regras de bloqueio: `208.4 MB` (pico `265.2 MB` durante compilação dos filtros).
- **Validação funcional (`ss` e `nslookup`):**
  - `ss -tulnp`: somente `AdGuardHome` escutando em `*:53` (UDP/TCP) e `*:8080` (TCP); porta `3000` encerrada.
  - `nslookup google.com 192.168.0.11` → resolução válida (IPv4 + IPv6).
  - `nslookup doubleclick.net 192.168.0.11` → bloqueado com sucesso (`0.0.0.0` e `::`).

### Fase 4 — Uptime Kuma + Healthchecks.io (Concluída e Validada)
- **Decisão arquitetural:** instalado `Node.js v20.19.2` + `npm 9.2.0` do repositório oficial do Debian 13 + **Uptime Kuma `2.5.13`** rodando nativamente via `systemd` **sem PM2** (economiza ~50–70 MB de RAM) e com banco **SQLite**.
- **Hardening `systemd`:** usuário de sistema dedicado sem shell (`uptimekuma`), `NoNewPrivileges=true`, `PrivateTmp=true`, `ProtectSystem=strict`, `ProtectHome=true`, `ReadWritePaths=/opt/uptime-kuma/data`, `MemoryMax=450M`.
- **Alertas:** configurados via **Gmail (SMTP porta `465` TLS + Senha de App com 2FA)** (boa prática IAM: credencial dedicada e revogável).
- **Monitores ativos no Uptime Kuma (5/5 UP):** `AdGuard Home - DNS` (`127.0.0.1:53`), `AdGuard Home - Web UI` (`http://127.0.0.1:8080`), `Gateway LAN` (`192.168.0.1`), `Internet (Quad9 9.9.9.9)` e `Vaultwarden - Healthcheck` (`http://127.0.0.1:8000/alive`).
- **Healthchecks.io (*Dead Man's Switch* externo):** configurado check `HomeSrv - LG X140` (`Period: 5m`, `Grace: 5m`, alerta por e-mail) via `healthchecks-ping.service` (`Type=oneshot`, 0 MB residentes) + `healthchecks-ping.timer`. **Higiene de segredos:** URL de ping armazenada em `/etc/homesrv/healthchecks.curl` com `chmod 600` e passada via `curl -K` (sem expor o UUID em units públicas nem em `ps aux`). Validado ao vivo (`Status: new -> up`).

### Fase 5 — Vaultwarden (Bitwarden Self-Hosted) + Tailscale HTTPS (Concluída e Validada)
- **Decisão arquitetural (sem Docker, sem compilar no Atom):** em vez do servidor oficial do Bitwarden (~2–4 GB RAM em Docker), adotado **Vaultwarden `1.37.5`** (Rust, 100% compatível com apps/extensões Bitwarden, backend SQLite) extraído diretamente da imagem oficial Debian (`docker.io/vaultwarden/server:latest`) via `skopeo` + `jq` + `tar` em pasta temporária no SSD (evitando consumo do `tmpfs` `/tmp` em RAM) e removido após extração.
- **Acesso privado & HTTPS (Zero Trust / Blue Team):** instalado **Tailscale `1.106.6-1`** via repositório APT oficial assinado com chave GPG (`trixie.noarmor.gpg`), *key expiry* desabilitado para operação 24/7, MagicDNS + certificados HTTPS automáticos ativados e publicado via `tailscale serve --bg http://127.0.0.1:8000` (sem necessidade de Nginx/Caddy extra e com **zero portas expostas na internet pública**).
- **Hardening `systemd` & aplicativo:**
  - Usuário dedicado sem shell (`vaultwarden`), binário e `web-vault` em `/opt/vaultwarden` pertencentes a `root:root` (somente leitura para o serviço), dados em `/var/lib/vaultwarden/data` (`chmod 700`), variáveis em `/etc/homesrv/vaultwarden.env` (`chmod 600`, `root:root`).
  - Serviço restrito a `127.0.0.1:8000` (loopback only), `/admin` desabilitado (sem `ADMIN_TOKEN`), `SHOW_PASSWORD_HINT=false`, `INVITATIONS_ALLOWED=false`, `SIGNUPS_ALLOWED=false` aplicado logo após criação da conta pessoal e 2FA TOTP habilitado.
  - Unit com hardening aplicado: `NoNewPrivileges=true`, `PrivateTmp=true`, `PrivateDevices=true`, `ProtectSystem=strict`, `ProtectHome=true`, `ProtectKernelTunables=true`, `ProtectKernelModules=true`, `ProtectControlGroups=true`, `RestrictNamespaces=true`, `LockPersonality=true`, `ReadWritePaths=/var/lib/vaultwarden/data` e `MemoryMax=250M`.
- **Backup automatizado e criptografado (testado em restauração):** script `/usr/local/sbin/vaultwarden-backup.sh` (`chmod 700`) agendado via `vaultwarden-backup.timer` (`03:30` diário, `Persistent=true`, retenção de 14 dias em `/var/backups/vaultwarden/`). Usa `sqlite3 .backup` (cópia atômica a quente segura em modo WAL) + `rsa_key.pem` empacotados em fluxo direto para `openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt` com chave de 256 bits em `/etc/homesrv/vw-backup.key` (`chmod 600`). Integridade validada via teste de descriptografia + `tar -tzvf -`.
- **Métrica consolidada final de RAM (Debian + AdGuard Home + Uptime Kuma + Tailscale + Vaultwarden ativos):**
  - Total usado: **`619 MiB`** de `1.9 GiB` (**`1.3 GiB` disponíveis**; **swap em `0 B`**).
  - `AdGuardHome.service`: `208.6 MB` (pico `265.2 MB`).
  - `uptime-kuma.service`: `131.3 MB` (pico `152.1 MB`, limite `450 MB`).
  - `tailscaled.service`: `37.0 MB` (pico `40.2 MB`).
  - `vaultwarden.service`: `8.7 MB` (pico `9.2 MB`, limite `250 MB`).
- **Firewall `ufw` consolidado:** mantidas regras LAN (`192.168.0.0/24`) nas portas `22/tcp`, `53/udp`, `53/tcp`, `8080/tcp`, `3001/tcp` + regra restrita de menor privilégio `443/tcp on tailscale0` (IPv4/IPv6).
- **Troubleshooting de rede:** identificado e resolvido conflito de dois servidores DHCP na sub-rede `192.168.0.0/24` (modem da operadora competindo com o TP-Link), centralizando DHCP e DNS no TP-Link.
