# 01 — Base 24/7, Memória (`zram`) e Hardening Inicial

Documentação das **Fases 0, 1 e 2**: preparação do hardware legado, instalação limpa do Debian 13 Headless, tuning de memória para 2 GB DDR2 e hardening da camada de sistema e acesso remoto.

---

## 1. Inventário de Hardware & Rede

- **Equipamento:** Notebook LG X140 (2010, chipset Intel NM10, BIOS Legacy MBR)
- **CPU:** Intel Atom N470 @ 1.83 GHz (1 core / 2 threads, `x86-64` baseline, até `SSSE3`, sem `AVX`/`AES-NI`, **TDP 6,5 W**)
- **Memória:** 2 GB DDR2 (2× 1 GB PC2-6400S, `1.9 GiB` utilizáveis)
- **Armazenamento:** SSD Kingston 120 GB (`ext4` em `/` + partição swap `/dev/sda5` de 2 GB)
- **Interface de rede:** Ethernet `enp1s0` (Realtek `RTL8102e/RTL8103e`, driver `r8169`) com reserva DHCP no roteador em `192.168.0.11/24`
- **Hostname / Usuário:** `homesrv` / `sysadmin` (`sudo`; conta `root` sem senha e login direto bloqueado)

### Estado Original do Hardware (Antes da Migração)

Antes de virar servidor Linux headless, o LG X140 rodava **Windows 7 (64-bit)** com upgrade para um **SSD Kingston de 120 GB** e **2 módulos de 1 GB DDR2**:

| Antes — LG X140 com Windows 7 | Especificações no Windows 7 | Interior — SSD Kingston 120 GB + 2× 1 GB RAM |
| :---: | :---: | :---: |
| ![LG X140 com Windows 7](../assets/lg-x140-windows7-antes.jpg) | ![Especificações do LG X140 no Windows 7](../assets/lg-x140-specs-windows7.jpg) | ![Interior do LG X140 com SSD Kingston 120 GB e 2x 1 GB DDR2](../assets/lg-x140-hardware-interno.jpg) |

---

## 2. Instalação Limpa — Debian 13.8.0 (Trixie) Headless

Gravada a ISO `debian-13.8.0-amd64-netinst.iso` em modo MBR/BIOS. Durante o instalador:
- **Sem ambiente gráfico** (desmarcados GNOME/XFCE/etc.).
- Selecionados apenas **`SSH server`** e **`standard system utilities`**.
- Atualização completa pós-instalação (`apt full-upgrade`) e habilitação de **`unattended-upgrades`** para patches de segurança automáticos.

---

## 3. Operação 24/7 com Tampa Fechada

Para operar o notebook como servidor headless com a tampa fechada (reduzindo poeira e consumo de energia da tela), foi criado um drop-in do `systemd-logind` em `/etc/systemd/logind.conf.d/lid.conf` (template em [`configs/lid.conf`](../configs/lid.conf)):

```ini
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
```

---

## 4. Otimização de Memória — `zram` com `lz4`

Com apenas 2 GB de RAM, evitar paginação prematura em SSD é fundamental tanto para responsividade quanto para longevidade do disco.

- **Dispositivo:** `/dev/zram0` de **`981 MB`** com algoritmo **`lz4`** e prioridade **`100`** (acima do swap em SSD `/dev/sda5`, prioridade `-2`).
- **Por que `lz4` em vez de `zstd`?** Em uma CPU Intel Atom single-core de 2010, o custo de compressão/descompressão de `lz4` é muito menor, priorizando baixa latência de CPU.
- **Parâmetros `sysctl`:** `vm.swappiness=100` e `vm.page-cluster=0` (otimizados para swap comprimido em RAM).
- **Baseline pós-reboot (idle):** **`312 MiB` usados / `1.6 GiB` disponíveis**.

---

## 5. Hardening do OpenSSH

Autenticação migrada para chave **`ed25519`** e hardening aplicado em `/etc/ssh/sshd_config.d/00-hardening.conf` (prefixo `00-` para respeitar a regra *first-match wins* do OpenSSH; ver [`configs/sshd-hardening.conf`](../configs/sshd-hardening.conf)):

```sshconfig
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
AllowUsers sysadmin
```

Validação executada via `sudo sshd -t` (sintaxe) e `sudo sshd -T` (configuração efetiva carregada pelo daemon).

---

## 6. Firewall Host-Based (`ufw`)

Como a operadora entrega um **prefixo IPv6 global roteável** diretamente na LAN, deixar portas abertas sem restrição de origem exporia o servidor à internet pública via IPv6.

Política aplicada:
- `default deny incoming`
- `default allow outgoing`
- `logging: on (low)`
- Regras explícitas liberando entrada **apenas** para a sub-rede local `192.168.0.0/24` (e, na Fase 5, porta `443/tcp` restrita à interface privada `tailscale0`).
