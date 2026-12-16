# 04 — Vaultwarden (Bitwarden Self-Hosted) + Tailscale Zero Trust

Documentação da **Fase 5**: implantação nativa do gerenciador de senhas **Vaultwarden** em Rust com acesso remoto privado via **Tailscale HTTPS**, sandboxing `systemd` e rotina diária de **backup criptografado AES-256** validado em teste de restauração.

---

## 1. Decisão Arquitetural: Vaultwarden Nativo via `skopeo`

- O servidor oficial do Bitwarden exige múltiplos containers Docker + banco SQL Server/PostgreSQL (~2–4 GB de RAM), inviável em 2 GB DDR2.
- O **Vaultwarden (`1.37.5`)** é uma reimplementação em **Rust** 100% compatível com todos os apps e extensões oficiais do Bitwarden (navegador, Android, iOS, desktop), operando nativamente com **SQLite** em apenas **`8.7 MB` de RAM**.
- **Extração limpa sem Docker e sem compilar Rust no Atom:** em vez de compilar por horas no Atom single-core ou usar scripts de terceiros não auditados, utilizamos o pacote oficial **`skopeo`** do Debian 13 + `jq` + `tar` para baixar a imagem oficial Debian (`docker.io/vaultwarden/server:latest`) em uma pasta temporária no SSD (evitando pressionar o `tmpfs` `/tmp` em RAM) e extrair **somente** o binário `/vaultwarden` e o frontend estático `/web-vault`.

---

## 2. Acesso Privado Zero Trust — Tailscale + `tailscale serve`

Os clientes Bitwarden exigem **HTTPS válido** (a *WebCrypto API* recusa operar em HTTP comum). Em vez de abrir portas `80/443` no roteador e expor o cofre à internet pública:

- **Tailscale `1.106.6-1`** instalado via repositório APT oficial assinado com chave GPG (`trixie.noarmor.gpg`), *key expiry* desabilitado para operação 24/7.
- **MagicDNS + HTTPS Certificates** habilitados na Tailnet, gerando certificados Let's Encrypt automáticos para `https://homesrv.<tailnet>.ts.net`.
- Publicado diretamente via **`tailscale serve --bg http://127.0.0.1:8000`** — elimina a necessidade de instalar Nginx ou Caddy (economizando RAM) e suporta WebSockets nativamente.
- **Firewall `ufw` (menor privilégio):** liberada apenas `443/tcp` na interface privada `tailscale0` (`sudo ufw allow in on tailscale0 to any port 443 proto tcp`). **Zero portas abertas na internet pública.**

---

## 3. Hardening do Serviço e da Aplicação

### Isolamento de Sistema (`vaultwarden.service`)
Template completo em [`configs/vaultwarden.service`](../configs/vaultwarden.service):
- Usuário de sistema dedicado sem shell (`vaultwarden`).
- Binário e `web-vault` em `/opt/vaultwarden` pertencentes a **`root:root`** (`0755`) — somente leitura para o serviço (impede adulteração do binário ou injeção de JS no frontend mesmo em caso de comprometimento do processo).
- Dados isolados em `/var/lib/vaultwarden/data` (`chmod 700`, `vaultwarden:vaultwarden`).
- Variáveis em `/etc/homesrv/vaultwarden.env` (`chmod 600`, `root:root`; modelo em [`configs/vaultwarden.env.example`](../configs/vaultwarden.env.example)).
- Diretivas `systemd`: `NoNewPrivileges=true`, `PrivateTmp=true`, `PrivateDevices=true`, `ProtectSystem=strict`, `ProtectHome=true`, `ProtectKernelTunables=true`, `ProtectKernelModules=true`, `ProtectControlGroups=true`, `RestrictNamespaces=true`, `LockPersonality=true`, `ReadWritePaths=/var/lib/vaultwarden/data` e `MemoryMax=250M`.

### Hardening da Aplicação
- `ROCKET_ADDRESS=127.0.0.1` e `ROCKET_PORT=8000` (loopback only — inacessível via HTTP direto na LAN).
- Painel `/admin` desabilitado por padrão (sem `ADMIN_TOKEN`).
- `SIGNUPS_ALLOWED=false` aplicado imediatamente após criação da conta pessoal.
- `INVITATIONS_ALLOWED=false` e `SHOW_PASSWORD_HINT=false`.
- **2FA (TOTP)** ativado na conta + clientes configurados no PC e celular.

---

## 4. Backup Criptografado Automatizado e Testado

Um gerenciador de senhas self-hosted exige garantia real de recuperação em caso de falha do SSD.

- **Script:** [`configs/vaultwarden-backup.sh`](../configs/vaultwarden-backup.sh) (`/usr/local/sbin/vaultwarden-backup.sh`, `chmod 700`, `root:root`).
- **Agendamento:** [`configs/vaultwarden-backup.service`](../configs/vaultwarden-backup.service) + [`configs/vaultwarden-backup.timer`](../configs/vaultwarden-backup.timer) — executa diariamente às `03:30` (`Persistent=true`, `RandomizedDelaySec=10m`, **0 MB RAM em idle**).
- **Backup atômico a quente:** utiliza `sqlite3 "$DATA_DIR/db.sqlite3" ".backup '$STAGE/db.sqlite3'"` em vez de `cp` simples, garantindo consistência mesmo com SQLite em modo WAL. Inclui também `rsa_key.pem`, anexos e sends.
- **Criptografia em fluxo (zero arquivo plano em disco):** `tar` envia direto via pipe para `openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt`, usando chave aleatória de 256 bits armazenada em `/etc/homesrv/vw-backup.key` (`chmod 600`, cópia offline guardada fora do servidor).
- **Retenção:** rotação automática de **14 dias** em `/var/backups/vaultwarden/` (`chmod 700`, arquivos `chmod 600`).
- **Validação de restauração (regra de ouro):** executada descriptografia somente leitura via pipe (`openssl enc -d ... | tar -tzvf -`), confirmando integridade de `db.sqlite3` e `rsa_key.pem`.

---

## 5. Métricas Finais Consolidadas

Com todos os serviços ativos simultaneamente (`AdGuard Home` + `Uptime Kuma` + `Tailscale` + `Vaultwarden`):
- **`vaultwarden.service`:** `8.7 MB` (pico `9.2 MB`)
- **`tailscaled.service`:** `37.0 MB` (pico `40.2 MB`)
- **Total do host:** **`619 MiB` / `1.9 GiB`** (**`1.3 GiB` livres** e **`0 B` de swap**).
