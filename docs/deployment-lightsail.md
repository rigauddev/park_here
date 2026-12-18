# Deploy do MVP no Amazon Lightsail

Este roteiro publica a homologação do ServiceHub em uma instância Lightsail
na região `sa-east-1` (São Paulo). Ele usa o compose de homologação já
existente; não use o `docker-compose.yml` de desenvolvimento em uma instância
pública, pois ele expõe portas do MySQL e executa a API com `--reload`.

## 1. Pré-requisitos

- Repositório no GitHub atualizado na branch `develop`.
- Conta AWS com faturamento configurado e um alerta de orçamento.
- Domínio ou subdomínio apontando para o IP estático da instância.
- IP público dos testadores, para restringir a homologação no Caddy.

O merge inicial deste MVP foi feito com fast-forward:

```text
feature/servicehub-rental-mvp -> develop
commit: f4213a3
```

## 2. Criar a instância

No console Lightsail, região **South America (São Paulo)**:

1. Crie uma instância Linux/Unix com Ubuntu LTS.
2. Para este MVP, escolha no mínimo **1 vCPU e 2 GB de RAM**. 1 GB é
   insuficiente para executar MySQL, API e tarefas de manutenção com folga.
   Se o Flutter for compilado dentro da própria instância, use 4 GB ou compile
   o artefato web em CI/local e envie apenas `deploy/web`.
3. Aloque um **Static IP** e associe-o à instância.
4. No firewall do Lightsail, deixe somente `22` (temporariamente ou limitado
   ao seu IP), `80` e `443`. Não abra `3306` nem `8000` para a internet.

O Lightsail fornece VPS, firewall, armazenamento, snapshots e outros recursos
em um pacote de preço previsível; confirme no console a elegibilidade e o valor
vigente do Free Tier da sua conta antes de contratar. Consulte a
[visão oficial do Lightsail](https://docs.aws.amazon.com/lightsail/latest/userguide/what-is-amazon-lightsail.html).

## 3. Preparar o servidor

```bash
sudo apt update
sudo apt install -y ca-certificates curl git ufw
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"
newgrp docker
docker compose version
git clone https://github.com/rigauddev/park_here.git
cd park_here
git checkout develop
git pull --ff-only origin develop
```

Abra o firewall local somente depois de confirmar que o acesso SSH continuará
disponível:

```bash
sudo ufw allow from SEU_IP_PUBLICO to any port 22 proto tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw --force enable
```

## 4. Gerar secrets e configurar o domínio

O arquivo nunca deve ser commitado:

```bash
python3 scripts/create_homolog_env.py \
  --domain app.servicehubstore.com.br \
  --allowed-ip SEU_IP_PUBLICO/32
chmod 600 .env.homolog
```

Para uma homologação pública, em que qualquer cliente possa acessar o domínio,
use o modo explícito abaixo. Ele libera IPv4 e IPv6 no Caddy. Não use essa
opção com dados reais ou com MFA desabilitado fora de homologação:

```bash
python3 scripts/create_homolog_env.py \
  --domain servicehub.servehttp.com \
  --public
chmod 600 .env.homolog
```

Para a homologação inicial sem domínio definitivo, mantenha no `.env.homolog`:

```env
EMAIL_ENABLED=false
MFA_ENABLED=false
```

O `compose.homolog.yml` já usa esses valores como padrão. Nesse modo, o login
não solicita código MFA e nenhum e-mail é enviado. Isso é apropriado somente
para o piloto restrito pelo firewall/Caddy; antes de qualquer uso público,
defina `EMAIL_ENABLED=true` e `MFA_ENABLED=true` após configurar o SES.

O domínio previsto é `app.servicehubstore.com.br`. Crie um registro DNS `A`
para esse host apontando para o Static IP; durante a homologação,
`servicehub.servehttp.com` pode continuar sendo usado.
Edite `.env.homolog` somente no servidor e preencha o SMTP quando o SES estiver
pronto. Não coloque tokens, senhas ou chaves no Flutter nem no Git.

## 5. Publicar API, banco e web

### Acesso seguro ao banco pelo MySQL Workbench

O MySQL da homologação fica acessível somente no próprio servidor em
`127.0.0.1:3307`. Não abra a porta 3306 no firewall público. Crie um túnel
SSH a partir do computador de administração:

```bash
ssh -N \
  -L 3307:127.0.0.1:3307 \
  -i ~/Downloads/LightsailDefaultKey-us-east-1.pem \
  ubuntu@3.213.5.221
```

No Workbench, use `127.0.0.1`, porta `3307`, usuário `parkhere`, banco
`parkhere` e a senha `DB_PASSWORD` definida somente no `.env.homolog` do
servidor. Para consultar usuários sem abrir o Workbench:

```bash
docker compose --env-file .env.homolog -f compose.homolog.yml \
  exec -T mysql sh -c "mysql -u\"\$MYSQL_USER\" -p\"\$MYSQL_PASSWORD\" \"\$MYSQL_DATABASE\" -e 'SELECT id,name,email,role,is_active FROM users ORDER BY created_at DESC LIMIT 50;'"
```

Compile o Flutter fora do servidor quando a instância tiver 2 GB:

```bash
cd parkhere_user_app
flutter build web --release \
  --dart-define=API_URL=https://app.servicehubstore.com.br/api \
  --output=../deploy/web
cd ..
```

Suba a stack de homologação:

```bash
docker compose --env-file .env.homolog \
  -f compose.homolog.yml up -d --build
docker compose --env-file .env.homolog \
  -f compose.homolog.yml exec -T api alembic upgrade head
docker compose --env-file .env.homolog \
  -f compose.homolog.yml exec -T api python -m app.scripts.seed_homologation
```

`seed_homologation` recria apenas o catálogo de homologação, sem reservas de
demo. Ele é destrutivo para as tabelas da aplicação (mantém o histórico do
Alembic), portanto faça backup antes de executar. Dados de demonstração devem
ser carregados separadamente e nunca misturados à base dos clientes-piloto.

O Caddy termina HTTPS e encaminha `/api` para a API. Verifique:

```bash
curl -fsS https://app.servicehubstore.com.br/health
docker compose --env-file .env.homolog -f compose.homolog.yml ps
docker compose --env-file .env.homolog -f compose.homolog.yml logs --tail=100 api
```

O seed é destinado a homologação e não deve ser executado em uma base com
dados reais. Para atualizar uma versão, faça `git pull --ff-only`, execute a
migration, faça backup e só então recrie os containers.

## 6. Backup e atualização

```bash
mkdir -p backups
PARKHERE_COMPOSE_FILE=compose.homolog.yml \
PARKHERE_ENV_FILE=.env.homolog \
bash scripts/backup_database.sh backups/parkhere-$(date +%F).sql.gz

docker compose --env-file .env.homolog -f compose.homolog.yml pull
docker compose --env-file .env.homolog -f compose.homolog.yml up -d --build
docker compose --env-file .env.homolog -f compose.homolog.yml exec -T api alembic upgrade head
```

Use também snapshots do Lightsail e mantenha uma cópia do backup fora da
instância. O volume `inspection_photos` contém fotos de inspeção e deve ser
incluído na rotina de backup antes do piloto.

## 7. E-mail e push

### E-mail transacional

Use **Amazon SES** para MFA, confirmação de cadastro e mensagens de reserva.
A conta começa em sandbox: remetente/domínio e destinatários precisam ser
verificados, e a saída para produção é solicitada separadamente por região.
Configure SPF, DKIM e DMARC no domínio e use o endpoint SMTP de SES da região
escolhida. O backend já aceita `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`,
`SMTP_PASSWORD`, `SMTP_FROM` e `EMAIL_PROVIDER=smtp` no `.env.homolog`.

O sandbox e as cotas do SES são regionais; consulte a
[documentação oficial de regiões e sandbox do SES](https://docs.aws.amazon.com/ses/latest/dg/regions.html).

### Notificação push

Para Android, iOS, web e Flutter, a opção mais simples para o MVP é **Firebase
Cloud Messaging (FCM)**. O Firebase Cloud Messaging é gratuito como serviço de
entrega de mensagens, mas exige projeto Firebase, configuração APNs para iOS,
permissões do app e um serviço confiável no backend para enviar tokens. A
[documentação oficial do FCM](https://firebase.google.com/docs/cloud-messaging)
descreve o fluxo servidor → dispositivo.

O Amazon SNS também pode entregar push e possui uma franquia de notificações no
Free Tier, mas SMS é cobrado por uso e país; não trate SMS como canal gratuito.
Veja a [página oficial de preços do SNS](https://aws.amazon.com/sns/sms-pricing/).

Neste commit, SES pode ser usado via SMTP; FCM/SNS ainda precisam da etapa de
integração de tokens, credenciais e endpoints antes de serem considerados
funcionais no produto.

### Credenciais do FCM HTTP v1

No projeto Firebase `servicehubstore`, abra **Configurações do projeto →
Contas de serviço**, gere uma nova chave privada e baixe o JSON. Esse arquivo é
um segredo: não o coloque no Git, no Flutter ou em respostas da API. No
Lightsail, armazene-o fora do repositório (permissão `600`) e injete o conteúdo
como segredo de runtime em `FCM_SERVICE_ACCOUNT_JSON`; informe também
`FCM_PROJECT_ID=servicehubstore`. Como alternativa operacional, o SDK Admin do
Firebase aceita `GOOGLE_APPLICATION_CREDENTIALS` apontando para o arquivo
protegido. A API HTTP v1 usa OAuth 2.0/conta de serviço para autorizar o envio,
e o aplicativo ainda precisa solicitar permissão, obter o token FCM e registrá-lo
em um endpoint do backend antes de `PUSH_ENABLED=true`.

Passos no console Firebase:

1. confirme o projeto `servicehubstore` e habilite o Cloud Messaging;
2. em **Contas de serviço**, crie a chave privada e baixe o JSON uma única vez;
3. configure `FCM_PROJECT_ID`, `FCM_SERVICE_ACCOUNT_JSON` e mantenha
   `PUSH_ENABLED=false` até que o endpoint de tokens e o app estejam testados;
4. para Android, adicione o `google-services.json`; para iOS, o
   `GoogleService-Info.plist` e a chave APNs no Firebase; depois teste token,
   foreground e background.

O envio pode ser direcionado a token de dispositivo, tópico ou condição. A
[documentação HTTP v1 do FCM](https://firebase.google.com/docs/cloud-messaging/send/v1-api?hl=pt-br)
detalha os destinos e as credenciais. Nunca use a chave privada no cliente.

### Configuração do aplicativo Flutter

#### Teste em aparelho Android na rede local

O servidor FastAPI local é publicado diretamente na porta `8000`; ele não usa
o prefixo `/api` (esse prefixo é adicionado pelo Caddy apenas em homologação).
Use o IP da máquina que executa os containers e mantenha o aparelho na mesma
rede Wi-Fi:

```bash
flutter run -d ID_DO_APARELHO \
  --dart-define=API_URL=http://192.168.1.8:8000
```

Não use `http://192.168.1.8:8000/api` no teste local. Para homologação, use
`https://servicehub.servehttp.com/api`. A chave VAPID é necessária somente no
Flutter Web; o Android usa a configuração nativa do Firebase.

Depois de autenticar no Firebase CLI, execute na pasta `parkhere_user_app`:

```bash
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --project=servicehubstore
flutter pub get
```

Selecione Android, iOS e Web somente quando cada plataforma estiver pronta. O
comando gera `lib/firebase_options.dart` e os arquivos nativos. Para Android,
confirme `android/app/google-services.json`; para iOS, confirme
`ios/Runner/GoogleService-Info.plist` e configure a chave APNs no Firebase/Xcode.
Esses arquivos identificam o aplicativo, mas devem ser gerados para o projeto
correto e não compartilhados entre clientes.

Após o login, o Flutter solicita permissão, registra a instalação no FCM e
envia o token para `POST /notifications/devices`. O backend não bloqueia o
login quando o Firebase ainda não foi configurado. Para o primeiro teste, use
um aparelho Android com Google Play Services ou um dispositivo iOS físico.

Para preparar a próxima etapa sem ativá-la na homologação, mantenha:

```env
PAYMENT_PROVIDER=mock
EMAIL_ENABLED=false
MFA_ENABLED=false
PUSH_ENABLED=false
AWS_REGION=sa-east-1
```

Para o Flutter Web, informe a chave VAPID pública somente na compilação do
frontend (ela não é uma credencial do backend):

```bash
flutter build web --release \
  --dart-define=FCM_WEB_VAPID_KEY="CHAVE_PUBLICA_VAPID" \
  --output=../deploy/web
```

O `firebase-messaging-sw.js` fica na raiz de `web/`. O navegador precisa estar
em HTTPS (ou `localhost`) e o usuário precisa aceitar as notificações no
Chrome. A conta de serviço do FCM HTTP v1 continua exclusiva do backend em
`FCM_SERVICE_ACCOUNT_JSON`.

Quando Mercado Pago, SES e FCM forem homologados individualmente, altere as
variáveis no servidor (nunca no Flutter), reinicie somente a API e valide o
healthcheck. O Mercado Pago exige webhook HTTPS com validação de assinatura; o
FCM HTTP v1 exige service account protegido no backend. Consulte as fontes
oficiais do [SES](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html),
[FCM HTTP v1](https://firebase.google.com/docs/cloud-messaging/send/v1-api) e
[webhooks do Mercado Pago](https://www.mercadopago.com.br/developers/pt/docs/checkout-pro-preferences/payment-notifications).

## 8. Checklist antes de compartilhar o endereço

- [ ] `develop` está no commit esperado e o working tree está limpo.
- [ ] Secrets não aparecem no Git, logs do navegador ou respostas da API.
- [ ] HTTPS, CORS e domínio foram validados.
- [ ] Porta 3306 não está acessível externamente.
- [ ] Migrations e seed executaram sem erro.
- [ ] Login/MFA, criação de reserva e check-in/checkout foram testados.
- [ ] Backup foi criado e uma restauração foi validada.
- [ ] SES ainda em sandbox ou produção aprovado, conforme o cenário.
- [ ] FCM configurado nos aplicativos antes de ativar push para usuários.
