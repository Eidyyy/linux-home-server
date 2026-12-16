# 03 — Observabilidade Interna e Externa (Uptime Kuma + Healthchecks.io)

Documentação da **Fase 4**: monitoramento contínuo dos serviços locais e conectividade da rede via **Uptime Kuma** (com alertas via Gmail TLS) combinado a um **Dead Man's Switch** externo no **Healthchecks.io** para detectar quedas totais de energia ou internet.

---

## 1. Uptime Kuma Nativo (Sem Docker e Sem PM2)

- **Stack:** `Node.js v20.19.2` + `npm 9.2.0` (repositório oficial Debian 13) + **Uptime Kuma `2.5.13`** rodando diretamente sob `systemd` com banco **SQLite**.
- **Por que sem PM2?** Eliminar o gerenciador PM2 economizou **~50–70 MB de RAM** e simplificou o ciclo de vida, deixando o próprio `systemd` responsável por reinício automático, logs (`journald`) e isolamento de segurança.
- **Consumo real:** **`131.3 MB`** residentes (pico `152.1 MB`, teto configurado em `450 MB`).

### Hardening `systemd` Aplicado (`uptime-kuma.service`)
- Usuário de sistema dedicado sem shell (`uptimekuma`)
- `NoNewPrivileges=true`
- `PrivateTmp=true`
- `ProtectSystem=strict` + `ProtectHome=true`
- `ReadWritePaths=/opt/uptime-kuma/data` (único diretório gravável no sistema)
- `MemoryMax=450M`

---

## 2. Estratégia de Alertas (IAM & Boas Práticas)

Notificações configuradas via **Gmail SMTP (porta `465` TLS)** utilizando **Senha de App dedicada com 2FA ativo** (credencial isolada e revogável individualmente, sem expor a senha principal da conta).

### Monitores Ativos (5/5 UP)

| # | Monitor | Tipo / Alvo | Objetivo |
| :-: | :--- | :--- | :--- |
| 1 | `AdGuard Home - DNS` | DNS (`127.0.0.1:53`) | Garante resolução DNS ativa |
| 2 | `AdGuard Home - Web UI` | HTTP (`http://127.0.0.1:8080`) | Valida interface administrativa do AdGuard |
| 3 | `Gateway LAN` | ICMP Ping (`192.168.0.1`) | Monitora conectividade com o roteador local |
| 4 | `Internet (Quad9)` | ICMP Ping (`9.9.9.9`) | Monitora conectividade externa WAN |
| 5 | `Vaultwarden - Healthcheck` | HTTP (`http://127.0.0.1:8000/alive`) | Valida saúde do cofre de senhas e runtime Rust |

---

## 3. Dead Man's Switch Externo — Healthchecks.io

Um monitor rodando dentro do próprio servidor não consegue enviar alerta se a **energia elétrica ou a internet de casa cair**. Para fechar essa lacuna de observabilidade:

- Criado check externo **`HomeSrv - LG X140`** no Healthchecks.io (`Period: 5m`, `Grace: 5m`, alerta por e-mail).
- Agendado via `healthchecks-ping.service` (`Type=oneshot`, **0 MB residentes**) + [`healthchecks-ping.timer`](../configs/healthchecks-ping.timer) a cada 5 minutos.
- **Higiene de segredos:** a URL com o UUID secreto **não** fica escrita na unit pública do `systemd` (evitando exposição em `systemctl cat` ou `ps aux`). Ela é armazenada em `/etc/homesrv/healthchecks.curl` (`chmod 600`, `root:root`) e carregada via `curl -K /etc/homesrv/healthchecks.curl`.
- Validado ponta a ponta no painel externo (`Status: new -> up`).
