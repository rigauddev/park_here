# Servidor local ServiceHub (operação sem internet)

Este documento descreve a instalação do servidor da unidade, dos dispositivos e da impressora Epson TM‑T20X. O servidor local continua atendendo a operação quando a internet cai e sincroniza os eventos quando a conexão volta.

## Topologia

Um computador fica ligado na rede local com IP reservado (exemplo `192.168.10.10`). Caixas, tablets de garçom, cozinha e celulares conectam-se ao mesmo Wi‑Fi/LAN. O computador executa API, banco e o agente de impressão; não exponha MySQL à internet.

Requisitos: Ubuntu 22.04/24.04, 4 GB RAM, 2 vCPU, 80 GB SSD, Docker e Docker Compose.

## Instalação

```bash
sudo apt update && sudo apt install -y ca-certificates curl git ufw
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"
newgrp docker
git clone https://github.com/rigauddev/park_here.git
cd park_here && git checkout develop
cp parkhere_backend/.env.example parkhere_backend/.env
docker compose up -d mysql api
docker compose exec -T api alembic upgrade head
docker compose --profile web up -d web
curl http://192.168.10.10:8000/health
```

No tablet/caixa, acesse `http://192.168.10.10:8080`. No APK de rede local, use `API_URL=http://192.168.10.10:8000/api`; `localhost` no celular aponta para o próprio celular.

## Epson TM‑T20X

No MVP a saída é cupom não fiscal; NFC‑e/SAT ficam para etapa posterior. Conecte a Epson ao computador servidor e instale CUPS:

```bash
sudo apt install -y cups
sudo systemctl enable --now cups
lpstat -p -d
sudo lpadmin -p servicehub-caixa -E -v usb://EPSON/TM-T20X -m everywhere
lp -d servicehub-caixa arquivo-teste.txt
```

Para impressora de rede use `ipp://IP_DA_IMPRESSORA/ipp/print`. Crie filas separadas (`servicehub-bar`, `servicehub-cozinha`) quando houver mais de uma impressora. O agente local registra `queued/printed/failed` e permite reimpressão autorizada pelo caixa.

## Operação offline

- Reservas, check-in/checkout, comandas, PDV, fila da cozinha/bar e consultas continuam no servidor local.
- Cada gravação recebe identificador idempotente e fica `pendente de sincronização` quando não há internet.
- Pagamento online, split, push externo, e-mail/WhatsApp e emissão fiscal não são confirmados offline; ficam pendentes.
- Quando a conexão retorna, eventos são enviados em ordem, com repetição segura e registro de conflitos. Nunca duplicar reserva, venda ou baixa de estoque.
- O cardápio pode ser lido na rede local por QR code; cliente sem conta apenas visualiza e cliente autenticado cria comanda local.

## Fotos de produtos e pratos

As imagens são armazenadas no volume persistente `convenience_product_images`, com upload autenticado para o catálogo. Use JPG, PNG ou WEBP, até 8 MB; prefira 1200×900 (4:3). Faça backup do volume junto com o banco.

## Backup e validação

```bash
docker compose exec mysql mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" parkfinder > backup.sql
docker run --rm -v park_here_convenience_product_images:/data -v "$PWD":/backup alpine tar czf /backup/convenience-images.tgz -C /data .
```

Antes de liberar a unidade: testar `health`, login de operador, reserva, abertura/fechamento de caixa, comanda por QR, fila cozinha/bar, impressão e restauração. Não abrir a porta 3306 para a internet.

## Cliente desktop e alternância online/local

Windows e macOS podem usar o ServiceHub pelo navegador ou por um aplicativo
desktop Flutter. O aplicativo desktop é apenas um cliente: ele continua usando
o servidor em nuvem quando há internet e usa o servidor local quando este está
disponível na rede. A troca não acontece sozinha ainda; nesta primeira versão o
usuário escolhe o ambiente em **Configurações → Servidor** (online ou local).

Para alternância automática será necessário um pequeno serviço de descoberta e
health-check (`/health`) que prefira o servidor local, mantenha uma fila
idempotente de eventos e volte à nuvem quando a conexão retornar. Sem um
servidor local ligado, ficar offline significa apenas consultar o que já foi
armazenado no dispositivo; não é possível confirmar uma operação nova com
segurança.

O mesmo código Flutter gera os clientes, mas os artefatos são específicos do
sistema operacional:

- Windows: `flutter build windows --release`;
- macOS: `flutter build macos --release` (precisa ser gerado em macOS com
  Xcode instalado);
- navegador: abre o front servido pelo computador local, por exemplo
  `http://192.168.10.10:8080`.

## Usar um Android como servidor local

É tecnicamente possível usar um Android dedicado como servidor experimental,
por exemplo um Galaxy S23 com 8–12 GB de RAM, por meio de Termux + Ubuntu
userspace. Porém, não é a opção recomendada para o servidor oficial da
unidade: Android encerra processos em segundo plano, pode trocar o IP, limita
serviços de rede e não oferece Docker/MySQL de forma suportada.

Se for usado em laboratório:

1. manter o aparelho ligado à energia e à rede Wi‑Fi, com IP reservado;
2. instalar Termux apenas pela F-Droid, configurar Ubuntu userspace e Python;
3. executar somente a API e um banco leve de testes, nunca dados de produção;
4. desativar otimização de bateria para o Termux e monitorar espaço/temperatura;
5. fazer backup frequente e usar outro computador como impressora/agente.

Para produção, prefira um mini-PC, notebook ou servidor Windows/macOS/Linux.
O Android continua sendo um excelente cliente de caixa, garçom e cozinha, mas
não deve ser a única cópia do banco da unidade.
