# Contratos De API

## Relatório financeiro turístico

`GET /tourism/commissions/report` retorna o resumo já separado para as abas
financeiras: `gross_sales_total` (venda ao cliente), `provider_payout_total`
(repasse ao parceiro executor), `agency_margin_total`, `company_net_total`,
`operator_total` e `affiliate_total`. Cada item em `items` expõe os mesmos
valores em `gross_sale`, `provider_payout`, `agency_margin` e `company_net`.
As chaves legadas `company_total` e `provider_total` continuam presentes para
compatibilidade com versões anteriores do Flutter.

Reservas turísticas retornam `passengers` com CPF e `payment_status` (`paid`,
`partial` ou `pending`). O pagamento em `POST /tourism/reservations/{id}/pay`
aceita `{ "payment_mode": "full" | "partial" }`; o estado também é refletido
na reserva e na lista de passageiros para a operação do passeio.

Este arquivo registra os payloads que o app Flutter espera do backend. Sempre que endpoint, schema ou campo mudar, atualizar aqui junto com o codigo.

## Afiliados do parceiro

`GET /partners/affiliates` é a visão do parceiro sobre seus vínculos de
indicação, independente do módulo (`tourism_company`, `vehicle_rental`,
`parking` ou futuros serviços). O retorno contém `items` com afiliado, código,
serviço/oferta, comissão, status e reservas convertidas, além de `summary` com totais
de vínculos, aprovados, pendentes, reservas confirmadas e comissões a pagar.
Essa rota não concede acesso à operação de guia nem à área do afiliado; exige
gestor/operador autenticado do mesmo tenant.

`POST /partners/affiliates/{link_id}/approve` somente aceita o vínculo. A
comissão não é definida na aprovação: ela é configurada pelo gestor no
serviço/oferta (por exemplo, `affiliate_commission_type` e
`affiliate_commission_value` no `POST /tourism/offers`) e acompanha cada
reserva convertida. O body da aprovação é opcional para compatibilidade.

`TourismOffer` retorna esses dois campos no payload. Ofertas antigas sem valor
por oferta usam a comissão padrão da unidade até serem editadas.

Para vínculos turísticos com `offer_id`, `offer_name` contém o nome da oferta
divulgada (por exemplo, `Volta à Ilha`). Quando o vínculo é do módulo inteiro,
`offer_name` é nulo e `service_name` identifica a unidade parceira.

## Frota de locação

### Identificação da unidade e erros acionáveis

Os endpoints de locação aceitam o `company_id` da unidade
(`rental_companies.id`). Por compatibilidade, também aceitam o `tenant_id`
somente quando existe uma única unidade de locação ativa para aquele parceiro.
Quando houver mais de uma unidade, a API responde `422` com o código interno
`RENTAL_UNIT_SELECTION_REQUIRED` e uma mensagem orientando a seleção da unidade.
O código e o contexto dos IDs ficam no log do servidor; não são exibidos ao
cliente.

Erros de unidade seguem o formato:

```json
{
  "detail": {
    "code": "RENTAL_UNIT_NOT_FOUND",
    "message": "A locadora selecionada não foi encontrada ou está inativa.",
    "action": "Volte para a lista de serviços e selecione a locadora novamente."
  }
}
```

Os códigos previstos são `RENTAL_UNIT_NOT_FOUND` (`404`),
`RENTAL_UNIT_FORBIDDEN` (`403`) e `RENTAL_UNIT_SELECTION_REQUIRED` (`422`).
O Flutter exibe `message` e, quando presente, `action`; suporte e observabilidade
usam `code` e os campos estruturados do log para diagnosticar rapidamente.

`PATCH /rentals/vehicles/{vehicle_id}/status?status=maintenance|blocked|available`
é exclusivo do gestor (ou administrador) e retira/recoloca o veículo no
catálogo. `maintenance` é usado quando uma revisão vencida foi agendada;
`available` só é aceito sem reserva confirmada ou check-in ativo.

`POST /rentals/maintenance` aceita `next_due_at` e `status` (`scheduled` ou
`completed`). Uma manutenção agendada não deve ser tratada como concluída; o
card da frota pode exibir o alerta até a revisão ser registrada.

Na reserva de veículo, a documentação da CNH não bloqueia o início do fluxo.
Se o cliente já possui perfil de locação, a CNH cadastrada é reutilizada; caso
contrário, ela pode ser anexada na etapa de documentação/check-in. O upload
aceita `valid_until=YYYY-MM-DD`, rejeita datas vencidas e retorna no perfil
`cnh_validation_status` (`missing`, `not_informed`, `valid` ou `expired`). A
retirada continua condicionada à documentação válida e à vistoria exigida.

## Dashboard agregado do parceiro

`GET /partners/dashboard` exige um usuário parceiro autenticado e retorna os
dados agregados da empresa, separados por matriz e filiais. Filtros opcionais:
`start=YYYY-MM-DD`, `end=YYYY-MM-DD`, `parking_id` e `service_type` (`parking`,
`guide`, `tourism`, `vehicle_rental`, `sports_field`, `hotel` ou `all`). O
período padrão são os últimos 30 dias. `tourism_company` é normalizado pelo
aplicativo para `tourism` antes da requisição.

O retorno contém `summary` (reservas, faturamento pago, ticket médio, unidades e
operadores), `units` (cada unidade com `service_type`, tipo `matriz`/`filial`,
vagas quando aplicáveis e receita),
`service_breakdown`, `modality_breakdown`, `monthly`, `customer_cities`,
`additional_services` (serviços extras cadastrados dentro das unidades, com
descrição, reservas e receita) e `staffing` (operadores, turnos e turnos sem
responsável). A API considera
faturamento somente de reservas com `payment_status=paid` e mantém a separação
por `tenant_id` no servidor. A unidade ativa mais antiga é tratada como matriz
até existir uma hierarquia explícita de unidades.

## Cadastro e validação de parceiro

`POST /partners/signup` recebe `service_type` (`parking`, `vehicle_rental`,
`sports_field`, `tour_guide`, `tourism_company` ou `affiliate`),
`company_name`, `document_type` (`cpf` ou `cnpj`), `document_number`,
`responsible_name`, `email` e `password`. Também aceita `phone`,
`has_insurance`, `insurance_provider`, `instagram` e `documents`. O nome da
empresa aceita até 40 caracteres. Cada item de `documents` contém
`document_type`, `file_name` e `content_base64`. Os documentos pessoais podem
ser enviados como `rg`/`cnh` único ou em pares: `rg_front` + `rg_back` ou
`cnh_front` + `cnh_back`, para captura guiada frente/verso. Para CNPJ são exigidos alvará e
RG ou CNH; para CPF é exigido RG ou CNH; seguro informado exige o documento da
apólice. O cadastro fica pendente de análise e não libera login até a aprovação
da equipe administrativa.

### Usuários do parceiro

- `GET /partners/operators` lista operadores do tenant.
- `POST /partners/operators` cria operador com `is_active=false`; somente o
  gestor parceiro pode criar operadores.
- `GET /partners/managers` lista gestores do tenant.
- `POST /partners/managers` cria gestor adicional com `is_active=false`; o
  limite é quatro gestores por parceiro e operadores não possuem acesso a
  esse endpoint.
- `PUT /partners/users/{user_id}/activation` recebe `{ "is_active": true|false }`.
  Apenas um gestor pode ativar ou desativar outro operador/gestor do mesmo
  tenant; o próprio gestor autenticado não pode ser desativado.

Durante os testes, `POST /auth/email/request-code` gera um token e o código
fixo `000000` é aceito por `POST /auth/email/verify-code`. Esse valor deve ser
substituído por código aleatório enviado por e-mail antes da produção.

`POST /partners/me/documents?document_type=alvara|rg|cnh|insurance_policy` recebe
multipart com o campo `file` para complementação após o cadastro. Para CNPJ,
alvará e RG/CNH são aceitos; para CPF, RG/CNH; seguro usa
`insurance_policy`.
Os arquivos ficam no volume local do backend e o cadastro passa para
`documents_submitted`.

## Aprovação de parceiros

- `GET /admin/platform-fees/partners` inclui `approval_status` e `documents`
  (`id`, `document_type`, `file_name` e `download_path`).
- `PATCH /admin/platform-fees/partners/{tenant_id}/approval` recebe
  `{ "stage": "documents"|"inspection", "decision": "approve"|"reject" }`.
  A aprovação documental avança para `waiting_inspection`; a aprovação da
  vistoria muda para `approved` e ativa o tenant. A reprovação suspende o
  tenant.
- `GET /admin/platform-fees/partners/{tenant_id}/documents/{document_id}`
  devolve o arquivo enviado para análise, somente para administradores.

## Entrada fora do horário

Uma chegada agendada fora do horário configurado não bloqueia a criação da
solicitação. A reserva é criada com `status=pending_operator_approval` e
`notification_status=awaiting_operating_hours_approval`; a vaga fica ocupada
para aquele horário. O pagamento, quando iniciado, permanece em
`paid_pending_approval` até a decisão do estacionamento.

- `POST /reservations/{reservation_id}/arrival-approval` recebe
  `{ "decision": "approve"|"reject" }` e pode ser usado por gestor, operador
  ou administrador do estacionamento. Aprovar confirma a reserva; rejeitar
  cancela a solicitação e libera a vaga.

## Afiliação de guia a estacionamento

- `GET /partners/guide/parkings` lista estacionamentos ativos e o status da
  solicitação do guia (`not_linked`, `pending` ou `approved`).
- `POST /partners/guide/parkings/{parking_id}` cria a solicitação do guia.
- `GET /partners/guide/requests` lista solicitações recebidas pelo parceiro de
  estacionamento.
- `POST /partners/guide/links/{link_id}/approve` recebe
  `{commission_type: "percentage"|"fixed", commission_value: number}` e
  aprova o vínculo. Percentual é limitado a 100; valor fixo representa reais
  por indicação.

## Resumo de pagamento

`GET /payments/reservations/{reservation_id}/quote` retorna `reservation_amount`,
`customer_fee_amount`, `establishment_fee_amount` e `total_amount`. As duas
taxas são configuradas pelo administrador do sistema em
`/admin/platform-fees`; o usuário vê o detalhamento antes de confirmar o
pagamento.

### Carteira no MVP

`GET /customer-assets/payment-methods` lista cartões mascarados do cliente
autenticado. `POST /customer-assets/payment-methods` recebe somente
`method_type` (`credit_card` ou `debit_card`), `brand`, `cardholder_name`,
`last_four`, `expiration_month`, `expiration_year` e `is_default`. Número
completo, CVV e campos extras são rejeitados. A rota só aceita papel `customer`.
`POST /customer-assets/payment-methods/{id}/default` escolhe o cartão padrão e
`DELETE /customer-assets/payment-methods/{id}` remove um cartão pertencente ao
cliente autenticado. A migration `fm1b2c3d4e5f` acrescenta metadados de exibição
à tabela `wallet_payment_methods`.

Os metadados mascarados ficam no banco por conta e sincronizam entre dispositivos.
Esse registro ainda não é um cartão utilizável para cobrança: pagamentos reais
exigem tokenização e armazenamento do token/referência pelo provedor. A ParkHere
não armazena PAN completo ou CVV; o CVV é informado somente no componente seguro
durante a autorização e descartado em seguida. Chaves Pix de recebimento são
exclusivas da conta de repasse do parceiro; clientes pagam por Pix gerado no
checkout. Cartões adicionados antes deste endpoint existiam apenas no cache do
aparelho e precisam ser cadastrados novamente uma vez; o cache antigo não é
associado automaticamente à conta para evitar migrar metadados entre usuários
que compartilham um dispositivo.

O administrador do sistema gerencia essas regras com `GET /admin/platform-fees`
e `PUT /admin/platform-fees/{service_type}`. Esses endpoints exigem o papel
`SUPER_ADMIN`; gestores de estacionamento e guias não alteram taxas globais.
`GET /admin/platform-fees/overview` apresenta indicadores das empresas,
unidades ativas, usuários e regras dos planos Free/Pro para o painel do admin.

`GET /admin/platform-fees/financial-report?tenant_id=&service_type=` fornece
ao painel administrativo o consolidado financeiro por parceiro e por serviço.
Aceita `parking`, `vehicle_rental`, `sports_field` e `tourism_company`; retorna
`received`, `accounts_receivable`, `platform_fees_received`,
`partner_payable`, quantidade de operações pagas/pendentes e o mesmo resumo
consolidado. Valores pendentes nunca são tratados como recebidos ou repassados.
Um parceiro com mais de um serviço recebe uma linha por serviço, inclusive
quando o primeiro serviço cadastrado (matriz) é de outro tipo.

O mesmo endpoint também retorna `transactions`, uma lista normalizada para o
relatório detalhado do administrador. Cada item contém `partner_name`,
`service_type`, `reservation_id`, `reservation_number` (identificador curto
para exibição), `value`, `administrative_fee`, `affiliate_fee`, `guide_fee`,
`affiliate_name` (quando identificado), `guide_name` (quando identificado),
`affiliate_code` (quando informado), `status`, `payment_status` e `created_at`.
O painel usa esses dados para
mostrar as colunas parceiro, reserva/venda, valor, taxa administrativa,
afiliado, guia/operador, status e detalhes da transação.

`summary.affiliate_guide_payable` soma exclusivamente as comissões de
afiliados e guias presentes nas transações. O campo não é uma nova taxa: são
valores recebidos ou conciliados pela plataforma para posterior repasse. A
política retornada em `payout_policy` informa o prazo operacional de até 5
dias úteis após a confirmação/conciliação. `summary.partner_payable` continua
representando o valor devido aos parceiros executores, separado dessas
comissões. Para o painel, `summary.affiliate_payable` e
`summary.guide_payable` apresentam os totais separados de cada grupo; quando
ausentes, o cliente pode usar o legado `affiliate_guide_payable` como
compatibilidade.

### Gestão administrativa de parceiros, taxas individuais e clientes

Todos os endpoints abaixo exigem `SUPER_ADMIN` e token Bearer.

- `GET /admin/platform-fees/partners` lista empresas (`tenants`), mesmo quando
  ainda não existe `PartnerProfile`, com `tenant_id`, nome/status, categoria e
  aprovação quando disponíveis, usuários associados, unidades, serviços
  ativos, quantidade de operadores e limite permitido. O limite incluído é de
  dois operadores por unidade ativa, acrescido de solicitações de pacotes
  aprovadas.
- O item de parceiro inclui `services`, com serviço/código/preço/status e,
  quando aplicável, a unidade à qual pertence.
- `PATCH /admin/platform-fees/partners/{tenant_id}/services/{service_type}/{service_id}/status`
  recebe `{"is_active": false}` para ativar/desativar serviços existentes dos
  tipos `parking` ou `tour_guide`. A API valida que o serviço pertence à
  empresa do caminho.
- `GET /admin/platform-fees/partners/{tenant_id}/fees` lista taxas globais e
  substituições individuais. Cada item contém `service_type`, modo, valor fixo,
  percentual, mínimo, máximo, `is_active` e `source` (`global` ou `partner`).
  Sem substituição individual, aplica-se a taxa global.
- `PUT /admin/platform-fees/partners/{tenant_id}/fees/{service_type}` grava a
  taxa específica do parceiro usando o payload padrão de taxa:

```json
{
  "service_type": "parking",
  "fee_mode": "hybrid",
  "fixed_amount": 0,
  "percentage": 5,
  "min_fee": 0,
  "max_fee": null,
  "is_active": true
}
```

- `GET /admin/platform-fees/customers?query=...` lista até 500 clientes do app;
  a busca opcional corresponde a nome, e-mail ou telefone.
- `PATCH /admin/platform-fees/users/{user_id}/status` recebe
  `{"is_active": false, "reason": "..."}` para suspender uma conta; o motivo
  (mínimo 5 caracteres) é obrigatório e é enviado ao usuário por e-mail. Para
  reativar, envie `{"is_active": true}`. Não permite alterar o
  superadministrador. Contas suspensas não podem iniciar login nem usar tokens
  previamente emitidos.
- `PATCH /admin/platform-fees/partners/{tenant_id}/status` suspende/reativa a
  empresa. A suspensão exige `reason`, grava auditoria e envia e-mail aos
  usuários ativos do parceiro. A reativação não reativa usuários suspensos
  individualmente.
- `PUT /admin/platform-fees/partners/{tenant_id}/operator-capacity` recebe
  `{"operator_limit": 6}` para definir a cota base manual. Pacotes aprovados
  continuam somados. A listagem separa `base_operator_limit`,
  `approved_extra_operators`, `operator_limit_override` e total efetivo para
  evitar contagem duplicada.
- `GET /admin/platform-fees/partners/{tenant_id}/units/{parking_id}` e `PATCH`
  exibem/alteram nome, endereço, cidade e coordenadas da unidade. A API valida
  que a unidade pertence ao parceiro informado.
- `GET /admin/platform-fees/partners/{tenant_id}/units/{parking_id}/fees`
  retorna a taxa efetiva por tipo de serviço e sua origem (`global`, `partner`
  ou `unit`). A precedência é unidade > parceiro > padrão global.
- `PUT /admin/platform-fees/partners/{tenant_id}/units/{parking_id}/fees/{service_type}`
  grava uma taxa específica da unidade. O cálculo de cobrança da reserva usa a
  mesma precedência para a taxa do estabelecimento.
- `GET /admin/platform-fees/partners/{tenant_id}/features` lista o catálogo
  compatível com o tipo de parceiro: dashboard, gestão de estacionamento,
  mapa/reservas, serviços, equipe, afiliações e caixa básico/Pro. Guias recebem
  dashboard, serviços, afiliações e vagas para serviços adicionais. Cada item
  contém nomes e descrições em português/inglês, acesso, classificação paga ou
  gratuita, `price`, `billing_period`, `billing_prices`, `payment_terms` e dados
  de solicitação por quantidade.
- `PUT /admin/platform-fees/partners/{tenant_id}/features/{feature_key}` grava
  ativação, classificação como paga, preços em `billing_prices` (`monthly` e
  `annual`) e `payment_terms`. Cada termo informa `minimum_months`,
  `installments` e descontos por `pix`, `credit_card` e `debit_card`. O plano
  mensal exige no mínimo seis meses; o anual representa doze meses.
- `POST /partners/feature-requests` recebe `feature_key`, `quantity`,
  `billing_period` (`monthly` ou `annual`) e `payment_method`. A API calcula o
  compromisso mínimo, desconto e total, grava um snapshot de `payment_terms` e
  retorna `total_price`, `gross_total`, `discount_percentage` e
  `contract_months`.
- `POST /partners/feature-requests/{request_id}/pay` registra o pagamento
  simulado e muda o pedido para `payment_received`.
- `POST /partners/feature-requests/{request_id}/receipt` só aceita pedidos em
  `payment_received`, recebe um arquivo PDF, JPG ou PNG de até 30 MB, altera o status para `pending_review` e guarda o
  arquivo no storage local do backend. `GET /partners/feature-requests` retorna
  as solicitações e seus estados. O meio de pagamento é uma declaração para
  conciliação manual; criação de cobrança e confirmação automática do Mercado
  Pago ainda não estão conectadas.

### Terminais e maquininhas (V2)

`PaymentTransaction` já guarda provedor, identificador externo, método, status
 e o snapshot do split. A integração de maquininha deve criar a cobrança com a
mesma referência externa da solicitação e receber webhook assinado do provedor.
O backend valida assinatura e idempotência antes de aprovar, recusar ou
estornar; o app nunca libera uma reserva apenas porque retornou da maquininha.
- `GET /admin/platform-fees/feature-requests` lista pedidos; o superadmin usa
  `PUT /admin/platform-fees/feature-requests/{request_id}/approve` ou
  `/reject` para analisar. A aprovação exige comprovante anexado, libera o
  módulo ou capacidade e grava auditoria. `GET
  /admin/platform-fees/feature-requests/{request_id}/receipt` fornece o
  comprovante apenas ao administrador.
- `GET /admin/platform-fees/operator-packages/requests/{request_id}/receipt`
  permite ao administrador consultar o comprovante de pacote de operadores;
  ambos endpoints limitam o caminho ao diretório de storage do tipo de pedido.
- Um serviço e uma unidade são incluídos por parceiro. Vagas adicionais de
  serviço/unidade são solicitadas em quantidade e aprovadas pela gestão. O
  backend impede exceder a capacidade em estacionamento e nos serviços do
  guia; serviços inativos continuam ocupando vaga. Uma unidade extra mantém a
  regra existente de dois usuários operadores adicionais.
- `GET /partners/me` retorna `features` como mapa por chave, inclusive os
  módulos bloqueados, com `name`, `name_en`, descrições, `is_enabled`,
  `is_paid`, `price`, `billing_period`, `requestable` e `quantity_based`. Inclui
  também `unit_count`, `unit_limit`, `service_count`, `service_limit`,
  `service_types`, `service_units` e `has_rental_service`. `service_units`
  contém id, nome, tipo, matriz/filial e unidade-pai; para operadores ele é
  filtrado pelos turnos ativos do dia. Isso permite montar o menu operacional
  por serviço sem criar um menu ou tenant separado para locação.
- O campo `service_units` também inclui unidades `tourism_company` (passeios)
  quando o parceiro possui esse módulo. A conveniência usa a unidade genérica
  nesses módulos; a rota legada de estacionamento não é chamada para eles.
  A resposta nunca inclui unidades `parking` para um tenant cujo catálogo não
  anuncia `parking` ou `sports_field`; isso evita que o menu de turismo ou de
  locação apresente mapa/serviços de estacionamento por herança do agregado
  legado. `service_count` para turismo é a quantidade de ofertas ativas.
- `POST /rentals/checkin` é exclusivo da equipe da locadora e exige quilometragem
  e exatamente cinco fotos de vistoria (lateral esquerda, lateral direita,
  frente, fundo e painel interno). O checkout também é restrito à equipe e
  exige as mesmas cinco fotos, sem selfie; a selfie do condutor continua
  exclusiva da retirada. Após o checkout a API coloca o veículo em
  `inspection`, exigindo a conferência/limpeza antes de voltar a `available`.
- Manutenções de veículos com custo geram automaticamente uma saída no livro
  financeiro com `service_type=vehicle_rental` e `service_unit_id` da locadora;
  o registro detalhado da manutenção continua sendo a fonte de peças, revisão
  e evidências.
- Rotas de estacionamento, serviços, equipe, afiliações, mapa, reservas e
  Financeiro Pro verificam entitlements no backend. Reservas também atendem o
  caixa básico, que permanece incluído.
- `GET /partners/financial-report` retorna os dados do relatório Pro e exige
  gestor/admin do parceiro e entitlement `financial_management` habilitado.
  Parceiros sem liberação recebem `403`; a tela não é a única barreira.
- `GET /admin/platform-fees/email-templates` lista modelos em `pt_BR` e `en`.
  `PUT /admin/platform-fees/email-templates/{template_key}/{locale}` atualiza
  nome, assunto e fragmentos HTML. Tipos iniciais: `welcome`, `mfa_code`,
  `user_deactivation`, `partner_deactivation`. Variáveis: `{{name}}`,
  `{{code}}`, `{{reason}}`, `{{company}}`, `{{slogan}}` e
  `{{company_footer}}`. A logo é anexada inline com Content-ID
  `parkhere-logo`; falhas de SMTP não desfazem alterações de conta.
- `GET /admin/platform-fees/audit-logs?limit=100` lista eventos administrativos
  (máximo 500) com autor, alvo, horário e detalhes.

Unidades administrativas atualmente são registros reais da tabela `parkings`;
parceiros de guia e demais categorias permanecem empresas/serviços próprios e
não recebem unidades de estacionamento artificiais. O relacionamento de
afiliação de guias continua limitado ao módulo atual de estacionamento. Antes
de lançar afiliação para hotéis, lava-jatos ou outros serviços, criar um vínculo
genérico entre guia, parceiro e serviço, com comissão por indicação e
aprovação do parceiro.

### Precedência e limites comerciais

Taxas globais são os padrões da plataforma. Uma taxa individual ativa substitui
o padrão para aquele parceiro e tipo de serviço; uma taxa de unidade substitui
as duas anteriores. Os registros ficam em `partner_platform_fees` e
`parking_platform_fees`. A regra comercial planejada para unidades e serviços é
um serviço incluído por parceiro e cobrança para unidades/serviços adicionais;
ela ainda precisa de catálogo de preços, contratação, confirmação de pagamento,
entitlements e auditoria antes de ser aplicada em produção. O limite atual
calculado para operadores é duas vagas por unidade ativa mais quantidades de
pacotes aprovados manualmente.

Guias parceiros usam `GET/POST /partners/guide/services` para cadastrar seus
próprios serviços turísticos, separados das afiliações a estacionamentos.

`POST /partners/parking-map/{parking_id}/slots/{slot_code}/block` alterna o
status operacional da vaga entre bloqueada e disponível. A vaga bloqueada não
é oferecida para novas reservas; o estacionamento permanece ativo e seus
dados históricos são preservados.

## Busca De Estacionamentos

`GET /parkings?city=Valenca`

`GET /parkings/cities?q=sao` retorna `{ "cities": ["São Paulo"] }` com as
cidades que possuem unidades ativas. A busca é normalizada para acentos e
retorna lista vazia para cidades sem serviço, sem lançar erro no aplicativo.
O cliente usa primeiro a geolocalização para selecionar a cidade mais próxima
e só consulta esse catálogo quando o usuário digita outra cidade.

Query:

```text
city: opcional, minimo 2 caracteres. Filtra por cidade sem diferenciar maiusculas/minusculas.
```

Response:

```json
[
  {
    "id": "parking-id",
    "name": "Estacionamento Central ParkHere",
    "address": "Rua Conselheiro Ferraz, Centro, Valenca - BA",
    "city": "Valenca",
    "lat": -13.3703,
    "lng": -39.0731,
    "availableSpots": 42,
    "pricing": {
      "firstHourPrice": 8.0,
      "additionalHourPrice": 4.0,
      "dailyPrice": 35.0,
      "weeklyPrice": 160.0,
      "monthlyPrice": 280.0
    },
    "rating": 4.8,
    "hasCarWash": true,
    "hasTourGuide": true,
    "hasTransportService": false,
    "hasCoveredArea": true,
    "hasVipSpots": true,
    "carWashPrice": 35.0,
    "tourGuidePrice": 50.0,
    "transportPrice": 0.0
  }
]
```

Observacoes:

- O app pode usar geolocalizacao local para ordenar ou centralizar o mapa.
- A previsao de chegada no app cliente pode ser estimada localmente no MVP.

## Gestao De Estacionamento

`GET /partners/parking-management`

`POST /partners/parking-management`

`PUT /partners/parking-management/{parking_id}`

O endereço de uma unidade é persistido de forma estruturada nos campos
`street`, `number`, `neighborhood`, `city` e `postal_code`. `address` continua
no contrato como representação legada/formatada para compatibilidade com
clientes antigos; novos clientes devem enviar os campos separados.

O request e a resposta de unidade incluem `work_regime`: `commercial`,
`three_shifts`, `24h_on_3off` ou `administrative_8h`. Esse campo descreve a
jornada usada pelo gerador e é separado de `has_24h_gate`, que só informa se a
portaria funciona 24 horas.

Operadores do mesmo tenant podem ser associados a uma ou mais unidades:
`GET/PUT /partners/operators/{operator_id}/parkings` recebe
`{"parking_ids": ["..."]}` e a resposta confirma os IDs persistidos. A tela
carrega os vínculos existentes antes de permitir edição. `GET /partners/operators`
também retorna o CPF cadastrado para consulta; e-mail e CPF aparecem como campos
somente leitura nos detalhes do operador. O gestor cria escalas com
`GET /partners/shifts` e `POST /partners/shifts`, informando `operator_id`,
`parking_id`, `starts_at` e `ends_at`. A API valida que operador e unidade
pertencem à mesma empresa, que o operador está associado à unidade e que ele não
tenha outro turno sobreposto em qualquer unidade (resposta `409`). Datas sem fuso
representam o horário local de Brasília; datas com fuso são convertidas para esse
fuso antes de persistir.

O limite básico de operadores é calculado por serviço operacional ativo: cada
unidade sem serviço cadastrado garante duas vagas; cada serviço ativo da unidade
garante mais duas vagas. Pacotes aprovados pelo administrador são somados ao
limite e não substituem essa capacidade básica.

O mapa operacional (`GET /partners/parking-map`) devolve `category_pricing` e
as tarifas de cada categoria (`uncovered_pricing`, `covered_pricing`). Ao criar
uma reserva operacional, o app apenas envia `spot_type` e `pricing_plan`; o
backend calcula o preço usando a tarifa cadastrada para aquela categoria.

Request:

```json
{
  "name": "Estacionamento Central ParkHere",
  "street": "Rua Conselheiro Ferraz",
  "number": "120",
  "neighborhood": "Centro",
  "postal_code": "45400-000",
  "address": "Rua Conselheiro Ferraz, Centro, Valenca - BA",
  "city": "Valenca",
  "lat": -13.3703,
  "lng": -39.0731,
  "arrival_tolerance_minutes": 5,
  "total_spots": 80,
  "available_spots": 42,
  "covered_spots": 24,
  "uncovered_spots": 56,
  "vip_spots": 3,
  "large_spots": 4,
  "bus_spots": 1,
  "pickup_spots": 4,
  "has_vip_spots": true,
  "has_24h_gate": true,
  "has_security_system": true,
  "wants_automatic_access": false,
  "has_automatic_access": false,
  "uncovered_pricing": {
    "first_hour_price": 8,
    "additional_hour_price": 4,
    "daily_price": 35,
    "weekly_price": 160,
    "monthly_price": 280
  },
  "covered_pricing": {
    "first_hour_price": 10,
    "additional_hour_price": 5,
    "daily_price": 45,
    "weekly_price": 210,
    "monthly_price": 360
  },
  "services": [
    {
      "code": "car_wash",
      "name": "Lavagem simples",
      "price": 35,
      "is_active": true
    }
  ],
  "is_active": true
}
```

Response: mesmo formato, acrescido de `id`.

Regras:

- Endpoint exige usuario parceiro do mesmo `tenant_id`.
- `covered_spots + uncovered_spots` deve bater com `total_spots` no app e no backend.
- `vip_spots`, `large_spots`, `bus_spots` e `pickup_spots` sao configurados pelo parceiro no cadastro do estacionamento.
- A soma dos tipos especiais nao pode passar `total_spots`.
- O mapa operacional usa essas quantidades para classificar as vagas; nao deve criar tipos especiais por regra fixa do numero da vaga.
- `city` e obrigatorio para busca multi-cidade.
- `arrival_tolerance_minutes` define por quanto tempo a vaga fica bloqueada apos a previsao de chegada.
- `checkin_geolocation_required` controla a exigência de GPS no check-in do
  cliente. O padrão é `true`; quando o gestor desativa, o cliente ainda deve
  concluir fotos e demais etapas, mas não precisa estar dentro do raio de 70 m.

## Mapa Operacional Do Parceiro

`GET /partners/parking-map`

Response:

```json
{
  "parking_id": "parking-id",
  "parking_name": "Estacionamento Central ParkHere",
  "total_spots": 80,
  "available_spots": 42,
  "pre_reserved_spots": 8,
  "occupied_spots": 3,
  "cancelled_spots": 2,
  "pre_reserved_amount": 84.0,
  "confirmed_amount": 126.0,
  "checked_in_amount": 90.0,
  "cancelled_amount": 28.0,
  "pending_payment_amount": 112.0,
  "paid_amount": 188.0,
  "services_amount_by_status": {
    "pre_reserved": 35.0,
    "confirmed": 70.0,
    "checked_in": 0.0,
    "cancelled": 0.0
  },
  "slots": [
    {
      "code": "V003",
      "type": "covered",
      "status": "pre_reserved",
      "reservation": {
        "id": "reservation-id",
        "customer_name": "Cliente ParkHere",
        "customer_phone": "+5575999999999",
        "vehicle_plate": "PKH1A23",
        "vehicle_model": "Chevrolet Onix",
        "status": "pre_reserved",
        "payment_status": "pending",
        "final_total": 42.5,
        "route_minutes": 14,
        "created_at": "2026-08-17T10:22:00",
        "checked_in_at": null,
        "arrival_estimate_at": "2026-08-17T10:36:00",
        "is_manual_arrival": false,
        "checkout_grace_minutes": 15,
        "checkout_excess_minutes": 0,
        "checkout_excess_amount": 0,
        "checkout_excess_paid_at": null
      }
    }
  ],
  "cards": "deprecated; usar campos agregados de valor e quantidade no nivel do estacionamento"
}
```

Regras:

- Parceiro e operador veem apenas reservas do proprio estabelecimento/tenant.
- Reservas de cliente avulso criadas no patio retornam `customer_name="Cliente avulso"`, `vehicle_plate` e `customer_phone` preenchidos pelos campos de portaria.
- O card da vaga deve mostrar a previsao em formato curto, por exemplo `14 min · 10h36`.
- Reserva operacional deve permanecer vinculada ao `spot_code` selecionado no mapa de vagas.
- Reserva cancelada entra nos indicadores de cancelamento, mas nao bloqueia vaga no mapa.
- Vaga pre-reservada deve exibir tempo restante ate `hold_expires_at`.
- Vaga em permanencia deve exibir tempo no patio e, quando houver, minutos/valor de excedente.
- Detalhes da vaga devem mostrar cliente, veiculo, periodo, pagamento, servicos e acoes operacionais permitidas.

## Pre-Reserva E Reserva

`POST /reservations/pre-checkin`

Request:

```json
{
  "parking_id": "parking-id",
  "vehicle_id": "vehicle-id",
  "spot_code": "V003",
  "spot_type": "uncovered",
  "arrival_estimate_at": "2026-08-17T10:36:00",
  "arrival_now": false,
  "walk_in_plate": null,
  "walk_in_phone": null,
  "is_manual_arrival": false,
  "pricing_plan": "hourly",
  "duration_hours": 2,
  "route_minutes": 14,
  "guide_user_id": null,
  "service_codes": ["car_wash"],
  "terms_accepted": true,
  "terms_version": "reservation-terms-2026-09-v1",
  "terms_locale": "pt_BR"
}
```

Response:

```json
{
  "reservation_id": "reservation-id",
  "walk_in_plate": null,
  "walk_in_phone": null,
  "status": "pre_reserved",
  "created_by_name": null,
  "created_by_phone": null,
  "payment_status": "pending",
  "spot_code": "V003",
  "route_minutes": 14,
  "expires_at": "2026-08-17T10:46:00",
  "arrival_estimate_at": "2026-08-17T10:36:00",
  "is_manual_arrival": false,
  "base_amount": 12.0,
  "services_amount": 35.0,
  "platform_fee_amount": 3.0,
  "final_total": 50.0,
  "terms_accepted_at": "2026-08-17T10:22:00Z",
  "terms_version": "reservation-terms-2026-09-v1",
  "terms_locale": "pt_BR",
  "accepted_terms": [
    {"service_type": "platform", "version": "reservation-terms-2026-09-v1", "text": "..."},
    {"service_type": "parking", "version": "reservation-terms-2026-09-v1", "text": "..."},
    {"service_type": "car_wash", "version": "reservation-terms-2026-09-v1", "text": "..."}
  ]
}
```

Regras:

- Backend recalcula valores e nao confia em total enviado pelo app.
- `terms_accepted=true`, `terms_version` atual e `terms_locale` (`pt_BR` ou `en`) sao obrigatorios. Sem aceite a API retorna `422`; se a versão estiver desatualizada retorna `409` para o app exibir novamente os termos.
- O backend persiste timestamp UTC, versão, idioma e snapshot do texto de intermediação, estacionamento e cada serviço selecionado; a resposta inclui `accepted_terms` para auditoria e consulta posterior.
- A versão atual é `reservation-terms-2026-09-v1`. Atualizar versão quando o texto mudar materialmente e atualizar o cliente antes de exigir a nova versão.
- Cliente deve informar `vehicle_id`; parceiro/operador deve informar `walk_in_plate` e `walk_in_phone`.
- Reservas criadas por operador/gestor deixam `user_id` nulo e retornam no
  endpoint operacional `created_by_name`, `created_by_phone` e `customer_phone`;
  o cliente pode ser associado posteriormente por telefone e placa.
- Para reserva criada por operador/parceiro, `arrival_now=true` grava o horario atual no servidor; se for agendada, `arrival_estimate_at` deve vir com timezone ou sera tratado como horario local de `America/Bahia`.
- Expiracao da pre-reserva usa `arrival_estimate_at + arrival_tolerance_minutes`.
- Ao nao informar `spot_code`, o backend escolhe uma vaga livre compativel com `spot_type`.
- Duas reservas simultaneas para a mesma vaga geram uma confirmacao e uma falha `409`.
- Reserva agendada futura deve validar horario de funcionamento, antecedencia maxima e politica de cancelamento antes da confirmacao.
- Politica de cancelamento deve explicitar prazo sem taxa, taxa do estacionamento, taxa ParkHere e regra de credito em carteira.

No check-in do cliente, `POST /reservations/{reservation_id}/checkin` recebe
`latitude` e `longitude` atuais na query. O servidor valida distância máxima de
70 metros do estacionamento e grava o horário e o usuário autenticado que
realizou a ação. Cada unidade possui `checkin_geolocation_required` (padrão
`true`), configurável pelo gestor. Quando estiver `false`, o cliente mantém as
demais etapas do check-in, mas não é bloqueado pela distância; gestores e
operadores continuam autorizados para a portaria do próprio tenant.

Na etapa de escolha do plano, o cliente pode consultar
`GET /parkings/{parking_id}/guides` e enviar opcionalmente o `guide_user_id` como
indicação. Isso é independente do extra pago `tour_guide`: indicar o guia não
contrata um passeio. A lista contém somente guias ativos com afiliação aprovada e
é vazia quando a unidade não aceita afiliados. Se o identificador não pertencer a
uma afiliação aprovada, se o guia não for um parceiro independente ou se a unidade
desativar afiliados, a API rejeita a reserva com `422`.
O backend calcula e congela `guide_commission_amount` na reserva, conforme a
comissão percentual ou fixa configurada pelo parceiro. O campo é uma comissão do
estabelecimento para o guia e não altera o total cobrado do cliente.

`GET /partners/guide/parkings` inclui `accepts_affiliates`, `offer_terms` e o
estado do vínculo. O guia pode solicitar afiliação somente quando
`accepts_affiliates=true`; caso contrário `POST /partners/guide/parkings/{id}`
retorna `409`. Em estacionamento, a adesão e as ofertas são configuradas por
unidade em `PUT /partners/parking-management/{parking_id}/guide-offer`, que aceita
`accepts_affiliates` e `terms` (`daily`, `weekly`, `monthly`, `long_term`). Para
ativar a adesão, todas as quatro modalidades precisam ter comissão positiva.

`GET /partners/guide/parkings` retorna `offer_terms` antes da solicitação de
afiliação, com valores independentes para `daily`, `weekly`, `monthly` e
`long_term`. O parceiro configura esses termos em
`PUT /partners/parking-management/{parking_id}/guide-offer`. Na aprovação, os
termos são copiados para a afiliação e ficam congelados para novas reservas.

**Regra de identidade:** todo parceiro, inclusive guia turístico, tem seu próprio
`tenant_id`, `Tenant` e `PartnerProfile`. A afiliação é uma relação entre o ID do
usuário guia e a unidade/serviço parceiro; nunca se reutiliza o tenant do
estacionamento para representar o guia. O cadastro padrão `/partners/signup` já
cria essa identidade independente. O seed local separa o guia de demonstração do
tenant do estacionamento e preserva os vínculos existentes.

**Extensão para novos módulos:** cada parceiro pode aceitar afiliados; ao publicar
um serviço afiliável, configura nele a modalidade e o valor da comissão (fixo ou
percentual). O serviço/reserva guarda uma cópia imutável da oferta e da comissão
aplicada. Guias solicitam vínculo com o parceiro/serviço, o parceiro aprova e a
indicação somente é contabilizada conforme o estado terminal elegível definido
pelo módulo (no estacionamento, reserva concluída). Hotéis, restaurantes,
lava-jatos, agências, transporte e novos catálogos devem reutilizar esse contrato
genérico por serviço, sem criar um `tenant_id` compartilhado nem acoplar a
indicação à compra de um serviço adicional.

A equipe ParkHere configura a taxa da plataforma em `guide_commission` por
`PUT /admin/platform-fees/guide_commission`. Essa porcentagem incide somente
sobre a comissão bruta do guia. A reserva guarda `guide_commission_amount`,
`guide_platform_fee_amount` e `guide_payout_amount`; esses campos aparecem
apenas nas respostas de gestão do estacionamento e do guia, nunca na resposta
do cliente.

O ranking do guia está em `GET /partners/guide/dashboard` e combina quantidade
de indicações concluídas, média das avaliações e total líquido a receber apenas
de reservas em status `completed`; canceladas/expiradas não geram repasse. A
resposta também separa indicações ainda pendentes de conclusão. O cliente pode
avaliar uma indicação concluída uma única vez em
`POST /partners/guide/reviews/{reservation_id}` com nota de 1 a 5.

## Cancelamento De Reserva

`POST /reservations/{reservation_id}/cancel`

Request:

```json
{
  "reason": "Cliente desistiu antes da chegada"
}
```

Response: `ReservationResponse` com:

```json
{
  "status": "cancelled",
  "cancelled_at": "2026-08-17T11:00:00",
  "cancellation_fee_amount": 1.0,
  "cancellation_credit_amount": 14.0
}
```

Cliente só pode cancelar diretamente a própria pré-reserva não paga (`status=pre_reserved` e `payment_status != paid`). Pagamento confirmado ou reserva confirmada retorna `409` e precisa de solicitação de reembolso; o endpoint atual não solicita nem executa estorno. `cancelled_by_user_id` e `cancelled_by_name` registram quem tomou a ação.

O cliente também precisa cancelar antes de `hold_expires_at`; vencida, a pré-reserva já é encerrada pela API. O app oculta o botão depois do prazo e sempre depende da revalidação do endpoint. Consulte [Ciclo de vida da reserva](reservation-lifecycle.md) para a matriz de estados e permissões.

`PATCH /admin/platform-fees/users/{user_id}/status` desativa ou reativa usuários de cliente e parceiro. Desativar exige motivo, define `is_active=false` e `deleted_at`; reativar limpa a data lógica. Autenticação e listagens operacionais omitem usuários com `deleted_at` preenchido. O painel administrativo mantém o registro visível para auditoria e eventual reativação; suas relações continuam no banco para preservar histórico.

`POST /admin/platform-fees/users/{user_id}/resend-activation` recria, somente
para administradores, o link de primeiro acesso válido por 48 horas. Exige
usuário ativo com troca de senha pendente, envia e-mail quando habilitado e
retorna o link apenas nesta ação explícita para cópia no WhatsApp.

O cliente também precisa cancelar antes de `hold_expires_at`; vencida, a pré-reserva já é encerrada pela API. O app oculta o botão depois do prazo e sempre depende da revalidação do endpoint. Consulte [Ciclo de vida da reserva](reservation-lifecycle.md) para a matriz de estados e permissões.

## Pagamento De Reserva E Excedente

### Compra de funcionalidade

`POST /partners/feature-requests/{request_id}/pay` registra o pagamento
simulado escolhido (Pix, crédito ou débito) e muda o pedido para
`payment_received`. Somente depois disso o botão de comprovante é liberado;
o upload muda o pedido para `pending_review`. Em produção este passo será
substituído pelo retorno/webhook do Mercado Pago.

`POST /payments/reservations/{reservation_id}/intent`

Request:

```json
{
  "method": "pix",
  "purpose": "reservation"
}
```

Para registrar pagamento em dinheiro no caixa:

```json
{
  "method": "cash",
  "purpose": "reservation",
  "cash_received": 20.0
}
```

Para pagar excedente de permanencia no checkout:

```json
{
  "method": "pix",
  "purpose": "checkout_excess"
}
```

Response:

```json
{
  "id": "payment-id",
  "reservation_id": "reservation-id",
  "provider": "mock",
  "is_simulated": true,
  "method": "pix",
  "purpose": "checkout_excess",
  "status": "pending",
  "gross_amount": 5.0,
  "platform_fee_amount": 0.0,
  "partner_amount": 5.0,
  "withheld_fee_amount": 0.0,
  "cash_received": null,
  "provider_fee_estimate": 0.0,
  "checkout_url": "https://www.mercadopago.com.br/checkout/v1/mock?ref=checkout_excess:reservation-id",
  "qr_code": "000201...",
  "external_reference": "checkout_excess:reservation-id",
  "split": [
    {
      "receiver": "parkhere_app",
      "amount": 0.0,
      "description": "Taxa ParkHere excedente"
    },
    {
      "receiver": "mp_seller_parkhere_seed",
      "amount": 5.0,
      "description": "Excedente de permanencia"
    }
  ]
}
```

Regras:

- `purpose=reservation` cobra o valor original da reserva.
- `purpose=checkout_excess` cobra somente o excedente calculado para plano por hora.
- `method=cash` so pode ser criado por parceiro/operador do mesmo tenant e exige `cash_received >= gross_amount`.
- Pagamento em dinheiro confirmado cria debito `partner_fee_debts` com a taxa ParkHere daquela reserva.
- Pagamento online futuro abate debitos pendentes do repasse do parceiro e retorna `withheld_fee_amount`.
- Confirmacao mock e idempotente: repetir `/payments/{payment_id}/confirm` nao duplica debito nem liquidacao.
- Checkout por hora permite tolerância de 10 minutos após o tempo contratado. O checkout não é automático: o operador registra a saída manualmente com uma foto da vaga quando o cliente sai sem finalizar.
- Se houver excedente sem pagamento, `POST /reservations/{reservation_id}/checkout` retorna `402` e mantem checkout bloqueado.
- A confirmacao de pagamento do excedente grava `checkout_excess_paid_at` e libera nova tentativa de checkout.
- O app chama primeiro o checkout. Quando a API responde `402`, usa os minutos e valor de excedente calculados no servidor e cria a intenção com `purpose=checkout_excess`; após confirmação, repete o checkout.

Regras:

- Cliente só pode cancelar diretamente pré-reserva não paga. Reserva paga deve passar por pedido de reembolso; o endpoint atual não executa esse fluxo.
- Operador pode cancelar somente pre-reserva ou reserva criada por ele enquanto nao houve check-in.
- Reserva com check-in so pode ser cancelada pelo gestor do parceiro.
- Cancelamento ate 5 minutos apos criacao nao cobra taxa.
- Apos 5 minutos, aplica taxa administrativa ParkHere configurada como `platform_fee.service_type=cancellation`.
- Taxa de cancelamento do parceiro por estacionamento entra no proximo bloco de politica operacional.
- Solicitação de reembolso precisa de recurso persistido, motivo, anexo opcional, transação de pagamento vinculada, cálculo sujeito à política vigente, prazo de três dias úteis e decisão administrativa auditável. Reembolso financeiro automático depende do provedor e não existe no mock. Direitos legais aplicáveis prevalecem sobre taxas configuradas.


## Revisao de servicos e pagamento simulado — 06/09/2026

### Gestao de estacionamento

O request existente de `/partners/parking-management` continua com `services`:
```json
{"services": [{"code": "car_wash", "name": "Lavagem", "price": 30, "is_active": true}]}
```
Demais campos obrigatorios do estacionamento permanecem obrigatorios.
`price` e tarifas por area devem ser finitos e >= 0. Codigo/nome sao aparados e nao
podem ficar vazios. Codigos duplicados no catalogo retornam 422. Latitude/longitude
respeitam os limites geograficos. A resposta de atualizacao inclui o catalogo recem-salvo.
Em `service_codes` da reserva, repeticoes sao consideradas uma unica contratacao.
Nao ha migration nova nesta rodada; snapshots de reservas anteriores sao preservados.

### POST /payments/reservations/{reservation_id}/intent

Request: `{"method":"pix","purpose":"reservation"}`.
`method`: `pix`, `credit_card`, `debit_card`, `cash`; `purpose`: `reservation`, `checkout_excess`.
Resposta mantem todos os campos existentes e adiciona `is_simulated` booleano.
No ambiente de simulacao: `provider="mock"`, `is_simulated=true`, `status="pending"`.
O QR/checkout desse modo sao ficticios e nao devem ser usados para transferencias.
`PAYMENT_PROVIDER` agora tem default `mock`. Configuracao explicita diferente de
`mock` retorna 503: a integracao real ainda nao foi ligada aos endpoints.
Reserva cancelada, concluida ou pre-reserva expirada retorna 409; excedente exige check-in.

### POST /payments/{payment_id}/confirm

Somente transacao `provider=mock` com ambiente `PAYMENT_PROVIDER=mock` pode ser
confirmada manualmente. Demais providers retornam 403. Confirmacao de uma transacao
ja paga e idempotente; transacoes pendentes nao reabrem reservas encerradas.
O app so usa essa confirmacao se o intent informar `is_simulated=true`, e exibe
que nenhuma cobranca real ocorreu. Sem reservation_id, o app retorna erro.
Compatibilidade: transacoes ficticias antigas rotuladas `mercado_pago` nao sao
confirmaveis por este endpoint; criar novo intent mock em reserva elegivel.

Cliente HTTP inicial: [Pix / Payments API oficial](https://www.mercadopago.com.br/developers/pt/docs/checkout-bricks/payment-brick/payment-submission/pix).
A chave `X-Idempotency-Key` e recebida do chamador. O cliente nao faz retentativas
automaticas nem aplica status na reserva. OAuth, persistencia do intent, webhook,
conciliacao e split precisam ser concluidos antes de conectar o transporte as rotas.
## Veiculos Do Cliente

`GET /customer-assets/vehicles` lista os veiculos do usuario autenticado.

`POST /customer-assets/vehicles` recebe `nickname`, `plate`, `brand`, `model`, `color`, `vehicle_document` (PDF), `ownership_type` e `is_active`. Ao ativar um veiculo, os demais ficam inativos.

Pre-reservas usam o tempo estimado da rota mais cinco minutos de tolerancia no MVP. A atualizacao do mapa entre operador e cliente usa o endpoint de mapa com recarga; webhook fica reservado para confirmacao externa do Mercado Pago.

## Tipos de vaga e disponibilidade — 07/09/2026

`GET /parkings` e `GET /parkings/{parking_id}` retornam a quantidade disponivel por categoria:
`coveredSpots`, `uncoveredSpots`, `vipSpots`, `largeSpots`, `pickupSpots`, `motoHomeSpots` e `busSpots`.
Os precos diarios e da primeira hora por area ficam em `coveredDailyPrice`,
`uncoveredDailyPrice` e nos campos correspondentes de `pricing`. O cliente deve
ocultar categorias com quantidade zero e enviar `spot_type` (`covered`, `uncovered`,
`vip`, `large`, `pickup`, `motorhome`, `bus` ou `any`) ao criar a pre-reserva.
O campo `moto_home_spots` foi adicionado ao request de gestao e exige migration
`e7f8a9b0c1d2_add_moto_home_spots`.

O cadastro de estacionamento exige que `total_spots` seja exatamente a soma
das categorias informadas. `category_pricing` permite enviar tarifas próprias
por categoria (`covered`, `uncovered`, `vip`, `large`, `pickup`, `bus`,
`motorhome`), cada uma com primeira hora, hora adicional, diária, semanal e
mensal. A migration `f1a2b3c4d5e6` cria o armazenamento desses preços.

`GET /reservations` retorna o histórico do cliente autenticado, incluindo
pré-reservas expiradas, canceladas, confirmadas, em check-in e concluídas.
Quando uma pré-reserva vence, seu `status` operacional passa para `cancelled`,
`payment_status` fica `expired`, `cancelled_at` e a razão automática são
registrados, e a vaga volta à disponibilidade. O app usa `payment_status` para
apresentá-la como **Expirada**, separando-a visualmente de um cancelamento pelo
usuário.
O retorno inclui `cancelled_by_user_id` e `cancelled_by_name`. O código exibido `PH-XXXXXXXX` é derivado do UUID e não substitui o identificador técnico. `GET /parkings` devolve `category_pricing` para que a escolha da categoria atualize os preços por hora, diária e mensal.

## Carteira e fotos de inspeção — 14/09/2026

Clientes cadastram somente cartões na carteira; pagamentos Pix geram o QR Code
no Mercado Pago durante a reserva. Usuários parceiros cadastram apenas a chave
Pix de recebimento na conta de repasse.
Os metadados de exibição dos cartões de clientes ficam no backend e acompanham a
conta entre dispositivos. `SharedPreferences` é somente cache local. PAN completo
e CVV não são armazenados nem enviados pela carteira. Cartões adicionados neste
MVP são perfis mascarados para teste e não autorizam pagamento real; isso depende
da integração de tokenização do Mercado Pago. Cartão salvo pelo provedor deverá
ser cobrado por referência/token e solicitar o CVV novamente quando necessário.

O endpoint `GET /reservations/{reservation_id}/photos` lista os metadados das fotos de inspeção disponíveis para o cliente ou equipe autorizada.

O endpoint `POST /reservations/{reservation_id}/photos?kind=...` aceita fotos do
check-in e checkout. O envio do checkout usa os mesmos tipos (`front`, `rear`,
`left`, `right`) e substitui o arquivo anterior da reserva. Os arquivos ficam
em armazenamento local temporário por 30 dias; sem incidente vinculado, ficam
aptos à remoção após esse prazo.

Para reservas horárias, após o pagamento e o check-in, o cliente deve concluir o checkout em até dez minutos após o tempo contratado. O checkout nunca é automático. O operador pode usar `POST /reservations/{id}/operator-checkout` com multipart (`reason` e uma foto `photo`) para registrar que o cliente saiu sem checkout e liberar a vaga.

Reservas com chegada fora do horário usam `status=pending_operator_approval` e
`notification_status=awaiting_operating_hours_approval`. A tela de reservas do
parceiro exibe um aviso persistente para a equipe. Push nativo e Web Push ainda
dependem da configuração do provedor de notificações; o contrato já mantém o
estado necessário para a futura entrega idempotente.

## Jornada e escalas — 10/09/2026

- `GET /partners/work-profiles` lista a jornada cadastrada por operador e unidade.
- `PUT /partners/work-profiles` recebe `operator_id`, `parking_id`, `daily_hours`,
  `lunch_minutes` e `days_off` (dias da semana, 0=domingo).
- `GET /partners/schedule-history` retorna alterações de jornada para auditoria.
  A escala deve ser gerada somente para operadores associados à unidade.
- `POST /partners/shifts/suggest` recebe `parking_id`, `operator_ids`, `starts_on`,
  `ends_on`, `daily_hours` e `work_regime`; `opening_time` e `closing_time` opcionais são usados
  quando a unidade ainda não possui grade semanal configurada. Retorna turnos rotativos, folgas sugeridas,
  `required_people` e `coverage_warning`. A sugestão é editável antes de gravar.
  `operator_id` pode ser nulo: nesse caso o turno fica como vaga aberta para
  atribuição posterior, sem bloquear a criação da escala.
  `three_shifts` gera três faixas de 8h a cada dia (deixa faixas sem operador
  abertas); `24h_on_3off` agenda plantão de 24h com ciclo de três dias de folga;
  `administrative_8h` gera jornadas limitadas a oito horas; `commercial` segue
  os horários semanais da unidade e pode sobrepor faixas para evitar intervalo
  descoberto. A API não exige que todos os turnos tenham operador.
  Operadores que já tenham escala no período em outra unidade não entram na
  sugestão e aparecem em `conflicting_operator_ids`; a gravação também bloqueia
  sobreposição para proteger a regra mesmo se a escala for alterada em paralelo.
  O gerador consulta `operating_hours` da unidade por dia da semana, ignora dias
  fechados e limita o turno ao fechamento configurado.
- `DELETE /partners/shifts/{shift_id}` cancela um turno e grava a alteração no
  histórico de auditoria.
- `PUT /partners/shifts/{shift_id}` atribui/troca o operador e permite ajustar
  início e fim. Body: `operator_id` (UUID ou `null` para deixar o turno aberto),
  `starts_at`, `ends_at`. O operador precisa estar ativo e associado à unidade;
  sobreposição de horário em qualquer unidade retorna `409 Conflict`. A resposta
  mantém `id`, `operator_id`, `parking_id`, `starts_at` e `ends_at`; a mudança é
  registrada em `GET /partners/schedule-history`.
- `GET /partners/shifts` continua retornando todos os turnos futuros e passados
  da empresa para o gestor, inclusive turnos sem responsável (`operator_id: null`);
  para operador, limita aos próprios turnos.

## Operadores adicionais (parceiro e administrador)

- `POST /partners/operator-packages/requests`: cria solicitação de operadores adicionais (`quantity`, `package_type`=`individual|package`, `amount`). Inicia em `pending_payment`.
- `POST /partners/operator-packages/requests/{id}/receipt`: multipart com comprovante PDF/JPG/PNG (até 30 MB). Atualiza para `pending_review` e grava o arquivo no armazenamento local da VPS.
- `GET /partners/operator-packages/requests`: lista solicitações da empresa.
- `GET /admin/platform-fees/operator-packages/requests`: administrador lista solicitações de todas as empresas.
- `POST /admin/platform-fees/operator-packages/requests/{id}/approve` ou `/reject`: administrador revisa a solicitação. Solicitações aprovadas ampliam o limite de operadores da empresa.

Operadores só recebem dados dos estacionamentos em que possuem `operator_parking_assignments`; o mapa e as reservas operacionais aplicam esse filtro no backend.

### Horário de funcionamento e acesso à reserva

`GET /parkings` inclui `isOpen` e `operating_hours`. O app usa esses campos para informar quando a unidade está fechada e oferece agendamento para uma data futura. A API continua validando o horário no servidor durante a criação da pré-reserva.

### Reservas: nome da unidade e expiração

`GET /reservations` e `POST /reservations/pre-checkin` retornam `parking_name`
para que o cliente identifique a unidade sem uma chamada adicional. A listagem
também executa a expiração dos holds vencidos de forma idempotente: a reserva
fica `cancelled`, o pagamento `expired` e a vaga é devolvida à capacidade.

## Serviços extras da unidade

`ParkingManagementRequest.services` usa tipos previamente cadastrados (`car_wash`,
`insurance`, `transport` e `vip_spot`). O campo `name` é derivado pelo sistema;
o parceiro informa apenas `description` opcional. O valor `price` é enviado como
zero: o serviço extra não é cobrado individualmente do cliente. A taxa pela
ativação/uso de serviços adicionais é configurada pela gestão do app e aplicada
pela funcionalidade de serviços extras.

O retorno do dashboard inclui `additional_services`, separado de
`service_breakdown`: cada item contém `code`, `name`, `description`, quantidade
de reservas e receita associada.
# Customer assets — tipos de veículo

`POST /customer-assets/vehicles` aceita `vehicle_type` (`car`, `motorcycle` ou
`bicycle`) e `bicycle_parts` opcional. Para bicicleta, `plate` representa o
número de identificação e `vehicle_document` mantém o nome do comprovante PDF.
Clientes antigos que não enviam o campo continuam sendo tratados como `car`.
# Pagamento de reservas horárias

`POST /payments/reservations/{reservation_id}/intent` aceita `latitude` e
`longitude` opcionais. Para clientes pagando uma reserva horária ou excedente
de checkout, os dois campos são obrigatórios e a API exige distância máxima de
70 metros do estacionamento. Reservas diárias, semanais e mensais não usam
essa validação no pagamento do check-in.
# Conveniências por unidade de serviço

O catálogo de conveniência é um módulo pago por unidade física. Além do
estacionamento, ele pode ser habilitado para `vehicle_rental` (locadora) e
`sports_field` (campos/quadras). O serviço `tour_guide`/afiliados não possui
catálogo de conveniência. Os endpoints legados de estacionamento continuam
válidos para compatibilidade; os endpoints genéricos usam `service_type` e
`service_unit_id`.

Endpoints genéricos:

- `GET|POST /partners/service-convenience/{service_type}/{service_unit_id}/conveniences`
- `PUT /partners/service-convenience/{service_type}/{service_unit_id}/conveniences/{product_id}`
- `GET|POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-categories`
- `GET|PUT /partners/service-convenience/{service_type}/{service_unit_id}/convenience-menu/settings`
- `GET /partners/service-convenience/public-menu/{service_type}/{service_unit_id}` (público)
- `POST|GET /partners/service-convenience/{service_type}/{service_unit_id}/convenience-orders`
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-orders/{order_id}/close`
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-orders/{order_id}/pay`
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-orders/{order_id}/whatsapp-link`
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-orders/{order_id}/workflow` avança a fila (`accept`, `reject`, `preparing`, `ready`, `served`) sem alterar o pagamento; `reason` é obrigatório ao recusar.
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/conveniences/{product_id}/image` recebe `multipart/form-data` (`file`) em JPG/PNG/WEBP até 8 MB e retorna `image_url` público para o cardápio.
- `POST|GET /partners/service-convenience/{service_type}/{service_unit_id}/convenience-sales`
- `POST /partners/service-convenience/{service_type}/{service_unit_id}/convenience-sales/{sale_id}/cancel`

`service_type` aceito: `parking`, `vehicle_rental`, `sports_field`. O campo
`parking_id` permanece opcional no payload para compatibilidade; novos módulos
devem preencher `service_unit_id`.

## Campos e quadras: disponibilidade e recorrência

Antes de persistir uma reserva, a tela deve validar todos os participantes:

- `POST /sports/customers/pre-register` recebe `{cpf, name, email, phone?}` e
  consulta/cria um usuário `customer`. O endpoint deve ser chamado ao avançar
  da etapa de participantes, antes de `POST /sports/reservations`; conflitos de
  e-mail/telefone impedem a criação da reserva e retornam mensagem clara.
  A resposta contém `{created, delivery, customer:{id,name,cpf,email,phone}}`.
  Assim não ficam reservas órfãs quando um pré-cadastro é inválido.
- Para cliente autenticado, o titular é criado automaticamente pela API; o app
  não deve reenviar o titular como participante.
- Datas retornadas pela API incluem offset UTC (`Z`); o cliente converte para o
  fuso local apenas na apresentação.

- `GET /sports/units/{unit_id}/calendar/public?day=YYYY-MM-DD` retorna os
  horários já ocupados sem exigir login, para a tela de reserva filtrar somente
  horários disponíveis antes do pagamento.
- `POST /sports/reservations/recurring` recebe `field_id`, `starts_at`,
  `ends_at` e `recurrence_until` (máximo de 12 meses). O sistema valida cada
  ocorrência semanal contra conflitos e cria todas como `pending`, com
  `payment_status=scheduled`.
- `POST /sports/reservations/{reservation_id}/approve` é restrito ao gestor e
  aprova todas as ocorrências do mesmo grupo. A cobrança só deve ser iniciada
  após a aprovação; a rotina de confirmação 24 horas antes permanece no fluxo
  de notificações/cobrança.

Gestores de uma unidade podem cadastrar produtos vendidos no local, separados
dos serviços extras da reserva:

- `GET /partners/parking-management/{parking_id}/conveniences`
- `POST /partners/parking-management/{parking_id}/conveniences`
- `PUT /partners/parking-management/{parking_id}/conveniences/{product_id}`
- `DELETE /partners/parking-management/{parking_id}/conveniences/{product_id}`
- `POST /partners/parking-management/{parking_id}/conveniences/{product_id}/image` recebe a foto persistente do produto e retorna `image_url`.

- `GET /partners/parking-management/{parking_id}/convenience-categories` lista
  categorias e subcategorias reutilizáveis do tenant.
- `POST /partners/parking-management/{parking_id}/convenience-categories` cria
  uma categoria nova; duplicatas ativas são reutilizadas.
- `POST /partners/parking-management/{parking_id}/convenience-sales` registra
  uma venda no caixa com produtos, quantidades, forma de pagamento e valor
  recebido. O retorno contém total e troco.
- `POST /partners/parking-management/{parking_id}/convenience-orders/{order_id}/workflow`
  avança a fila (`accept`, `reject`, `preparing`, `ready`, `served`) sem alterar o pagamento.

O payload usa `category_id`, `category`, `subcategory`, `name`, `description`, `price`,
`barcode` e
`is_active`. A exclusão é lógica. O acesso é limitado ao tenant da unidade;
operadores podem consultar, mas somente gestor/admin pode alterar.
Enquanto `convenience_management` não estiver liberado, as rotas retornam
`403` com `code=feature_locked`. O pagamento de uma solicitação reserva a
capacidade imediatamente; a gestão administrativa ainda pode revisar o pedido.

### Conta de repasse Pix do parceiro

`GET /partners/payout-account` retorna somente dados mascarados da conta Pix do
parceiro autenticado. `PUT /partners/payout-account` recebe `pix_key`,
`account_holder_name` e `account_holder_document` (CPF/CNPJ). O documento deve
ser igual ao documento validado no cadastro do parceiro; caso contrário a API
recusa a alteração. A conta fica com `verificationStatus=pending_provider_verification`
até a integração Mercado Pago/OAuth confirmar a titularidade. O cliente não
possui conta de repasse e não pode acessar essas rotas.

## Taxas administrativas e conveniência (2026-10)

- `GET /admin/platform-fees` continua retornando `service_type` e agora também
  `service_name`, `service_name_en`, `description` e `description_en`, para a
  tela administrativa explicar exatamente qual serviço está sendo tarifado no
  idioma selecionado.
- `POST /partners/parking-management/{parking_id}/conveniences` aceita
  `stock_quantity` opcional. Nulo significa que o estoque não é controlado;
  quando informado, a venda valida e reduz a quantidade.
- `GET /partners/parking-management/{parking_id}/conveniences` retorna
  `stock_quantity`.
- `POST /partners/parking-management/{parking_id}/convenience-sales` rejeita
  venda acima do estoque e retorna `receipt` com número, data e
  `is_fiscal=false`. Esse comprovante é operacional e não substitui documento
  fiscal.

### Mercado Pago (primeira integração)

O provedor permanece `mock` por padrão. Para homologação real, configure no
backend `PAYMENT_PROVIDER=mercado_pago`, `MERCADO_PAGO_ACCESS_TOKEN` e
`MERCADO_PAGO_WEBHOOK_URL`. O endpoint de intenção cria uma preferência Checkout
Pro em `POST /checkout/preferences` e retorna `checkout_url`/`provider` sem
expor o token ao aplicativo. A confirmação do pagamento real não é aceita pelo
botão do app: `POST /payments/webhooks/mercado-pago` consulta o pagamento na API
do Mercado Pago e só então atualiza a transação e a reserva. Em produção,
configure `MERCADO_PAGO_WEBHOOK_SECRET`. O endpoint valida os headers oficiais
`x-signature` e `x-request-id` com HMAC-SHA256 antes de consultar o pagamento.
OAuth do parceiro e split Marketplace ficam para a segunda etapa; até lá o
snapshot de split permanece no banco para conciliação.

### Checkout operacional

Quando a reserva foi criada pela equipe do estacionamento (`is_manual_arrival=true`),
o operador usa o checkout normal: envia a foto de saída em
`POST /reservations/{id}/photos?kind=spot_exit` e conclui em
`POST /reservations/{id}/checkout`. Para reservas criadas pelo cliente, a tela
oferece duas ações: checkout normal, com foto e validação de pagamento, ou
`POST /reservations/{id}/operator-checkout`, com foto da vaga liberada e motivo
registrando que o cliente não realizou o checkout.
### Caixa do turno do operador

Os caixas de estacionamento e de conveniência usam a mesma sessão de turno,
mas mantêm saldos separados. O operador deve abrir a sessão antes de acessar
mapa de vagas, reservas ou ponto de venda. Ao fechar, as rotas operacionais
retornam `403` até a abertura de uma nova sessão; escala, perfil, ajuda e conta
de repasse continuam disponíveis.

`GET /partners/cash-session` retorna a sessão aberta (`{"open": false}` quando
não há sessão).

`POST /partners/cash-session` recebe:

```json
{
  "parking_id": "uuid",
  "parking_opening_cash": 100.0,
  "convenience_opening_cash": 0.0
}
```

Regras da Abertura de Caixa e Turno:
- O operador pode abrir o caixa se tiver um turno escalado ativo ou se estiver associado àquela unidade (`OperatorParkingAssignment`) pelo gestor.
- Ao abrir o caixa, se não houver um `OperatorWorkShift` aberto, o sistema cria o turno automaticamente, garantindo que o operador não fique bloqueado na operação.
- `convenience_opening_cash` é opcional (default 0); o operador pode operar apenas com o fundo de estacionamento sem a obrigatoriedade de caixas separados confusos.

`POST /partners/cash-session/close` recebe os valores finais dos dois caixas e
opcionalmente `closing_notes`. O retorno inclui os valores de abertura e
fechamento e os horários da sessão. A sessão é vinculada ao operador e à
unidade do turno, permitindo auditoria e fechamento independente dos caixas.

### Perfis e regras de acesso

Gestores de parceiros podem consultar e criar perfis em
`/partners/permission-profiles` ou definir diretamente as permissões do operador
no diálogo de gerenciamento de equipe. Cada perfil e operador contém permissões granulares:
- `cash.manage`: Abrir e fechar caixa e turno operacional.
- `parking_map.view`: Visualizar mapa de vagas.
- `parking_map.edit`: Editar disponibilidade e bloqueio de vagas.
- `reservations.view`: Ver reservas recebidas.
- `reservations.create`: Criar reserva operacional.
- `checkin.own`: Realizar check-in de veículos.
- `checkout.own`: Realizar checkout de veículos.
- `payments.receive`: Receber pagamentos no local.
- `convenience.sell`: Operar PDV e caixa da conveniência.
- `convenience.view`: Visualizar conveniência.
- `reservations.cancel_own`: Cancelar reserva própria.
- `reservations.edit`: Editar reservas.
- `reservations.delete`: Excluir reservas.
- `convenience.edit` / `convenience.delete`: Manutenção de produtos.

`PUT /partners/operators/{id}/permission-profile` associa permissões ou perfil
ao operador com registro em auditoria.

### Reserva Operacional Diária com Calendário

`POST /reservations/pre-checkin` aceita `pricing_plan="daily"` com `duration_hours = days * 24`.
O backend calcula `base_amount = daily_price * ceil(duration_hours / 24)`.
O app móvel exibe o seletor de calendário (`showDateRangePicker`) exibindo as datas e a contagem de dias selecionados.

### PDV de Conveniência: Vendas, Histórico, Desconto, CPF e Cancelamento

1. `POST /partners/parking-management/{parking_id}/convenience-sales`:
   - Aceita `customer_cpf` (opcional, até 14 caracteres) para emissão de comprovante com dados do cliente.
   - Cada item aceita `discount_percent` (0 a 100%). Requer permissão `convenience.discount` para o operador conceder descontos.
   - Retorna comprovante não fiscal com o total, desconto concedido, CPF e itens.

2. `GET /partners/parking-management/{parking_id}/convenience-sales?limit=50`:
   - Lista as últimas vendas da unidade, incluindo status (`completed`, `cancelled`), operador, CPF, total faturado, descontos e itens vendidos.

3. `POST /partners/parking-management/{parking_id}/convenience-sales/{sale_id}/cancel`:
   - Cancela a venda de conveniência e estorna automaticamente o estoque dos produtos.
   - Permissão necessária: `convenience.sales.cancel`. Caso o operador não possua essa permissão, o endpoint exige `manager_password` para validação com a senha de um gestor da empresa.

### Painel Financeiro Pro e Resumo Consolidado

`GET /partners/financial-summary?period_days=30`:
- Retorna os dados financeiros separados entre Estacionamento e Conveniência, além do Consolidado:
  - `parking`: `paid_count`, `refunded_count`, `cancelled_count` (informativo, sem impacto no caixa), `gross_revenue`, `refunds_amount`, `platform_fees`, `net_revenue` e `average_ticket`.
  - `convenience`: `completed_count`, `cancelled_count`, `gross_revenue`, `discounts_given`, `cancelled_amount` e `net_revenue`.
  - `consolidated`: `total_gross_revenue`, `total_refunds`, `total_platform_fees`, `total_net_revenue` e `total_operations`.

### Busca e Associação de Reserva por Código (Cliente)

1. `GET /reservations/search-by-code?code={code}`:
   - Permite que o motorista pesquise uma reserva feita pelo operador no balcão usando o código recebido por WhatsApp ou comprovante impresso.
   - Retorna os detalhes da reserva, unidade, placa, valor e indicação `can_claim: true/false`.

2. `POST /reservations/associate`:
   - Recebe `code`. Associa a reserva à conta do cliente autenticado e vincula ao veículo cadastrado correspondente à placa.

Administradores do sistema podem criar usuários administrativos em
`POST /admin/platform-fees/system-users`. O usuário recebe o papel
`system_admin_operator`, começa inativo e não pode autenticar até ser ativado
por outro administrador. O e-mail é obrigatório e será a identidade do MFA.
O backend gera uma credencial aleatória somente em hash, marca a troca de senha
como obrigatória e envia um link de primeiro acesso com validade de 48 horas;
senha, token e credencial nunca aparecem na resposta. A resposta inclui apenas
`id`, `name`, `email`, `role`, `is_active`, `email_verified` e
`activation_email_sent`.
# Checkout Transparente (homologação)

`POST /payments/reservations/{reservation_id}/transparent-order`

Request:

```json
{"method":"credit_card","purpose":"reservation","latitude":-13.37,"longitude":-39.07}
```

`method` aceita `pix`, `credit_card` e `debit_card`; `purpose` aceita
`reservation` e `checkout_excess`. O endpoint nunca recebe número do cartão ou
CVV. A conta do cliente precisa ter e-mail válido. O backend cria a Order em
modo manual com `total_amount`, `items`, `payer.email`, `processing_mode` e
idempotência. O app deve tokenizar os dados com o SDK do Mercado Pago e enviar
o token somente na etapa de pagamento do SDK.

Response:

```json
{"transaction_id":"...","reservation_id":"...","provider":"mercado_pago","order_id":"...","client_token":"...","status":"created","amount":10.0,"method":"credit_card","external_reference":"reservation:..."}
```

O resultado final é reconciliado por webhook; o cliente não pode marcar uma
transação como paga. Em homologação, configure `PAYMENT_PROVIDER=mercado_pago`
e credenciais apenas no backend.

## Gestão Financeira Pro: Centros de Custo e Lançamentos Manuais

### 1. `GET /partners/financial-summary`
- Parâmetros opcionais: `start_date` (YYYY-MM-DD), `end_date` (YYYY-MM-DD), `period_days` (inteiro), `parking_id`, `rental_company_id`, `service_unit_id` e `service_type`.
- Datas em formato calendário são inclusivas: `end_date=2026-11-27` abrange
  todos os lançamentos e reservas até `27/11/2026 23:59:59.999999`, não
  apenas os registros criados à meia-noite.
- `parking_id` filtra simultaneamente as receitas de reservas e as vendas de conveniência daquela unidade; sem o filtro, o resumo permanece consolidado para todo o tenant.
- `service_unit_id` é o filtro genérico da unidade matriz/filial e deve ser usado pelas telas novas; ele filtra reservas, lançamentos e conveniência vinculada à mesma unidade, independentemente do tipo de serviço.
- Se omitidos, o padrão é o **mês calendário atual** (do primeiro ao último dia).
- Response inclui:
  - `consolidated`: Receita bruta combinada, estornos, taxas da plataforma, receita líquida real e número de operações.
  - `parking`: Faturamento de vagas, estornos, taxas e ticket médio.
  - `rental`: Reservas de locação pagas, estornos, taxas da plataforma, receita líquida e ticket médio.
  - `sports`: Reservas pagas/canceladas de campos e quadras, receita líquida e ticket médio.
  - `tourism`: Reservas turísticas, pré-reservas, cancelamentos, comissões de afiliado/operador e receita líquida.
  - `convenience`: Vendas no balcão, descontos, cancelamentos e receita líquida.
  - `filters`: filtros aplicados ao resumo. O consolidado soma os serviços, mas cada bloco permanece separado para conciliação por matriz/filial.
  - `manual_entries`: `total_income`, `total_expense`, `incomes_count`, `expenses_count`.
  - `cash_bleeds`: `total_amount`, `count`.

## Locação: disponibilidade por período

### `GET /rentals/companies/{company_id}/availability`
- Query obrigatória: `start_date` e `end_date` em ISO-8601.
- Query opcional: `group_id` para filtrar a categoria comercial.
- Retorna somente veículos ativos sem reserva garantida sobreposta no período;
  pré-reservas sem pagamento não bloqueiam a frota, enquanto reservas com valor
  integral ou taxa de reserva paga permanecem bloqueadas. O endpoint também
  aplica uma janela operacional de 3 horas entre a devolução de uma reserva e
  a próxima retirada, destinada à vistoria e limpeza do veículo. A tela do
  cliente deve consultar este endpoint depois que o período for escolhido.

### 2. `GET /partners/financial/cost-centers`
- Retorna lista de centros de custo ativos do parceiro (com auto-seeding de centros padrão caso ainda não existam: Operacional, Administrativo, Manutenção, etc.).
- Response: `[{"id": "...", "name": "...", "code": "...", "type": "both|revenue|expense", "is_active": true}]`

### 3. `POST /partners/financial/cost-centers`
- Request: `{"name": "...", "code": "...", "type": "both|revenue|expense", "parking_id": "..."}`
- Response: Status 201 com o centro de custo criado.

### 4. `DELETE /partners/financial/cost-centers/{id}`
- Desativação lógica do centro de custo (`is_active = false`). Status 204.

### 5. `GET /partners/financial/entries`
- Filtros opcionais: `start_date`, `end_date`, `entry_type` (`income` | `expense`), `cost_center_id`, `service_unit_id` e `service_type` (por exemplo `tourism_company`, `sports_field`, `vehicle_rental` ou `convenience`). Padrão: mês atual.
- Response: Lista ordenada por data decrescente com centro de custo vinculado, responsável, valor e forma de pagamento. O livro também inclui movimentos operacionais de reservas e vendas do PDV, identificados por `source` (`reservation` ou `convenience_sale`) e, quando aplicável, `reservation_id`/`sale_id`. Reservas turísticas podem trazer `provider_payout_amount`, `agency_revenue`, `affiliate_commission_amount` e `operator_commission_amount`.

### 6. `POST /partners/financial/entries`
- Request:
  ```json
  {
    "entry_type": "income|expense",
    "category": "Manutenção",
    "description": "Troca de lâmpadas do estacionamento",
    "amount": 150.00,
    "payment_method": "pix",
    "account_id": "uuid-da-conta-financeira",
    "cost_center_id": "uuid...",
    "entry_date": "2026-10-31T12:00:00Z"
  }
  ```
- Response: Status 201 com registro salvo e status `completed`.

### 7. `GET /partners/financial/reservations`

Relatório normalizado de reservas de todos os módulos. Substitui o consumo do
relatório legado exclusivo de estacionamento na aba financeira.

- Filtros opcionais: `start_date`, `end_date`, `service_type`, `service_unit_id`
  (`parking`, `vehicle_rental`, `sports_field`, `tourism_company` ou `all`) e
  `limit` (máximo 200).
- Os filtros de data em `YYYY-MM-DD` também são inclusivos para o último dia
  selecionado.
- Response: `{ "items": [{ "reference": "TUR-...", "service_type":
  "tourism_company", "service_name": "Serviços turísticos", "unit_name":
  "Agência · Passeio", "status": "confirmed", "payment_status": "partial",
  "amount": 500, "received_amount": 200, "created_at": "..." }], "total": 1 }`.
- O endpoint não retorna CPF, telefone, e-mail, token, cartão ou outros dados
  pessoais de clientes.

### 8. Contas financeiras e livro-caixa

- `GET /partners/financial/accounts` lista as contas ativas do tenant.
- `POST /partners/financial/accounts` recebe `name`, `account_type`
  (`cash|bank|pix|card|other`), `opening_balance` e, opcionalmente,
  `service_type`/`service_unit_id`.
- `DELETE /partners/financial/accounts/{id}` faz desativação lógica; não apaga
  lançamentos já auditados.
- `POST /partners/financial/entries` exige `account_id`. O servidor valida
  que a conta pertence ao tenant autenticado, persiste o ID e uma cópia do
  nome para preservar o histórico. Isso impede lançamento manual sem origem ou
  destino financeiro conciliável.

### 9. Folha de pagamento

- `GET /partners/financial/payroll?competence=AAAA-MM` lista folhas do tenant.
- `POST /partners/financial/payroll` recebe colaborador, competência, bruto,
  descontos, vencimento, conta e centro de custo. Cria somente uma conta a
  pagar; não altera o livro-caixa.
- `POST /partners/financial/payroll/{id}/pay` marca a folha como paga e cria
  uma única saída `Folha de pagamento` vinculada ao lançamento. Repetir a
  chamada não cria despesa duplicada.
- Os três endpoints exigem gestor com `financial_management` ativo e nunca
  retornam folhas de outro tenant.

## Sangria de Caixa (Conveniência & Estacionamento)

### 1. `POST /parkings/{parking_id}/cash-bleed`
- Registra a retirada física de dinheiro da gaveta de caixa para cofre ou depósito.
- Request: `{"amount": 200.00, "reason": "Recolhimento para cofre", "notes": "Notas altas"}`
- Response: Dados da sangria, identificação do operador, data e comprovante emitido.

### 2. `GET /parkings/{parking_id}/cash-bleeds?limit=50`
- Retorna o histórico de sangrias do estacionamento/conveniência ordenadas por data decrescente.

## Contratação e Ativação Direta de Funcionalidades

### `POST /partners/features/{feature_key}/activate`
- Permite contratação direta ou ativação de teste gratuito sem aprovação manual:
- Request:
  ```json
  {
    "modality": "trial|direct_debit|pix|credit_card|debit_card",
    "billing_period": "monthly|annual"
  }
  ```
- Regras:
  - `trial`: Ativa teste gratuito por 30 dias (`trial_ends_at = now + 30d`, `is_trial = true`).
  - `direct_debit`: Ativa com débito automático via split de taxas das reservas. O valor da mensalidade entra em `accumulated_debt` e é cobrado automaticamente quando houver repasses de reservas que cubram o valor.
  - `pix`, `credit_card`, `debit_card`: Ativação direta via pagamento.
- Response:
  ```json
  {
    "success": true,
    "feature_key": "financial_management",
    "is_enabled": true,
    "is_trial": false,
    "billing_modality": "direct_debit",
    "accumulated_debt": 79.90,
    "requires_restart": true,
    "message": "Funcionalidade ativada com cobrança automática via débito no split de taxas das reservas."
  }
  ```
- Ao receber `requires_restart: true`, o aplicativo exibe o aviso ao usuário, limpa o cache local e desloga para refazer o login com as permissões atualizadas.

# Locação de veículos (ServiceHub)

## Configuração comercial da locadora

`PATCH /rentals/companies/{company_id}` é restrito ao gestor da locadora ou
administrador da plataforma. Ele atualiza somente as regras do serviço, sem
alterar os dados cadastrais já aprovados do parceiro:

```json
{
  "operating_hours": {"monday": {"open": "08:00", "close": "18:00", "enabled": true}},
  "settings": {
    "reservation_fee_mode": "percentage",
    "reservation_fee_value": 50,
    "refund_deadline_hours": 72,
    "after_deadline_policy": "credit_70",
    "basic_protection_required": true
  }
}
```

`RentalCompanyOut` passa a retornar `settings` e `terms_file_url`.
`POST /rentals/companies/{company_id}/terms` recebe PDF de até 15 MB e retorna
uma URL autenticada; `GET /rentals/companies/{company_id}/terms/{name}` só é
acessível ao cliente autenticado ou à equipe autorizada da locadora.

### Revisão após devolução

`POST /rentals/checkout` não volta o veículo diretamente ao catálogo. Depois
da vistoria de devolução, seu status passa a ser `inspection`.

`POST /rentals/vehicles/{vehicle_id}/inspection-complete` é exclusivo da
equipe da própria locadora e muda somente veículos em `inspection` para
`available`. Isso mantém a janela obrigatória de revisão breve, lavagem e
registro de ocorrência entre duas locações.

## Comandas do cliente

`GET /customer-assets/convenience-orders` lista as comandas vinculadas ao
cliente, incluindo unidade, itens, status, forma e local de pagamento.
`POST /customer-assets/convenience-orders/{order_id}/pay` recebe
`payment_location` (`cashier` ou `table`) e `payment_method`. No caixa, a
comanda é finalizada; na mesa, permanece aberta com `payment_location=table`
para que o garçom conclua o recebimento no PDV. O cliente só pode acessar as
próprias comandas.

`GET /rentals/companies` lista empresas ativas. Clientes veem as empresas
publicadas; parceiros veem apenas as unidades do próprio tenant.

`GET /rentals/companies/{company_id}/vehicles` lista veículos disponíveis para
clientes e toda a frota ativa (incluindo reservados e em manutenção) para o
gestor/operador do tenant.
As configurações publicadas da unidade (proteções, cláusulas do seguro,
cancelamento, requisitos e regras de entrega/devolução) são incorporadas ao
`terms_text` do contrato gerado por `GET /rentals/reservations/{id}/contract`.
O campo `specifications.rental_conditions` do veículo pode complementar as
condições exibidas no card e no contrato, permitindo edição por veículo sem
alterar o contrato genérico dos demais serviços.
`POST /rentals/companies` e `POST /rentals/vehicles` são restritos ao gestor do
tenant e exigem que o parceiro de locação esteja aprovado pela plataforma. O
preço diário é cadastrado pelo gestor e nunca é confiado ao app.

`POST /rentals/reservations` recebe `company_id`, `vehicle_id`, `start_date`,
`end_date`, `extras` e `km_start`. Clientes e equipe autorizada da locadora
podem criar reservas; no fluxo assistido a API exige o perfil de locação e a
CNH completa do condutor (um PDF ou frente e verso em imagem). A foto do
condutor é registrada somente no check-in de retirada. A API valida período,
disponibilidade e calcula `base_amount`, `customer_fee_amount`,
`establishment_fee_amount`, `platform_fee_amount`, `final_total` e o snapshot
das taxas no backend. A taxa do cliente entra no total pago; a taxa do parceiro
é retida no repasse. `GET /rentals/reservations` retorna as reservas do cliente
autenticado ou do tenant do parceiro.

`GET /rentals/companies/{company_id}/customers/{customer_id}` retorna somente
os dados de identificação e o estado documental necessário para a reserva
assistida (`has_cnh_document`, `has_cnh_back_document`,
`cnh_document_is_pdf` e consentimento). Os
arquivos permanecem protegidos nos endpoints de verificação; a URL da imagem
ou do PDF não é exposta no payload.

Cada resposta de reserva também inclui `approval_status` (`approved` ou
`pending_approval`) e `approval_mode_snapshot` (`automatic` ou `manual`). A
locadora define `settings.reservation_approval_mode`. No modo automático, a
agenda livre aprova a solicitação na criação; no modo manual, ela entra na
fila sem bloquear o veículo até o aceite. `POST
/rentals/reservations/{reservation_id}/approve` é exclusivo da equipe da
locadora e revalida a disponibilidade antes de mudar o status para aprovado.
Reservas assistidas criadas por operador ou gestor já nascem aprovadas: o
atendente não precisa aceitar uma reserva que ele próprio está registrando.

`POST /rentals/reservations/{reservation_id}/pay` preserva o endpoint legado
para compatibilidade. O registro operacional de pagamento deve usar
`POST /rentals/reservations/{reservation_id}/payment-confirmation` e não
depende de aceite prévio do parceiro.

Enquanto a integração está em desenvolvimento,
`POST /rentals/reservations/{reservation_id}/payment-confirmation` permite que
um operador ou gestor registre manualmente um pagamento presencial já conferido
(`method` e `payment_mode`). A operação confirma a reserva aprovada e é
restrita à equipe da própria locadora. O contrato é
assinado na etapa de retirada, antes do check-in, para que a impressão reúna
o resumo final da reserva e os aceites. Essa operação não representa
uma cobrança automática nem substitui o futuro webhook autenticado.

As respostas de `GET /rentals/reservations` e de criação de reserva incluem
`customer_name`, `customer_cpf`, `customer_email` e `customer_phone` para que
a equipe gere o contrato e o comprovante da locação. Esses campos são
restritos ao cliente titular, à equipe da locadora responsável e à gestão da
plataforma; não devem ser expostos em listagens públicas.

`POST /rentals/checkin` recebe `reservation_id`, quilometragem, fotos, itens e
observações e registra a primeira etapa da retirada com cinco fotos do veículo:
lateral esquerda, lateral direita, frente, fundo e painel interno. A reserva só
é movida para `checked_in` após a captura facial em
`POST /rentals/reservations/{id}/checkin-face`, feita pela equipe ou pelo
cliente. `POST /rentals/checkout` exige
check-in, registra quilometragem/fotos/itens/avarias, libera o veículo e move a
reserva para `completed`. Fotos são referências temporárias; não enviar dados
de cartão ou credenciais nesses payloads.

Uma `RentalCompany` representa uma unidade do módulo de locação dentro de um
tenant de serviços. Pode receber `parent_unit_id` e `parent_service_type` para
ser organizada como filial de qualquer outro módulo; `parent_parking_id` existe
apenas para compatibilidade com a matriz de estacionamento. A API valida a
matriz de estacionamento quando esse campo legado é usado. `VehicleCreate` exige
`vehicle_type` (`car`, `motorcycle`, `bicycle` ou `quadricycle`; os valores
legados `suv`, `pickup`, `van`, `scooter`, `bus`, `truck`, `motorhome` e
`electric_car` continuam aceitos para compatibilidade).
Também aceita `photo_urls` (até oito referências de imagens próprias ou de um
catálogo licenciado) e `specifications` (metadados do modelo/ano, incluindo
`group_code` (`A`, `B` ou `C`) e `category` (`hatch`, `sedan`, `suv`, `pickup`,
`truck` ou `van`)). `vehicle_condition` informa `new` ou `used`; para veículos
usados o cadastro exige `current_odometer` e `last_service_odometer`. Veículos
novos começam com odômetro zero. A busca de
catálogo é feita sob demanda e retorna sugestões de fontes públicas; fotos
reais devem ser revisadas pelo parceiro ou substituídas por uploads próprios.

`GET /rentals/companies/{company_id}/groups` lista os grupos comerciais da
locadora. `POST /rentals/groups` cria um grupo editável e reutilizável; planos
e veículos podem referenciar `group_id`. O seed fornece Econômico, SUV conforto
e Duas rodas, mas o gestor pode duplicar/editar grupos após a aprovação.
Cada grupo retorna `is_blocked`; `PATCH /rentals/groups/{group_id}/block?blocked=true|false`
bloqueia/desbloqueia a categoria para novas reservas quando a frota estiver
sem disponibilidade. O bloqueio não apaga veículos nem reservas existentes.

Uma locadora é um serviço/unidade do parceiro, não uma funcionalidade paga
separada. A conta do parceiro continua usando a mesma tela Minha empresa para
listar estacionamento, locação e demais serviços; a gestão específica da
locação abre frota, grupos, planos, reservas, manutenção e checkout. Cada
unidade pode cadastrar uma logo própria com `POST /rentals/companies/{id}/logo`
(JPG, PNG ou WEBP, até 10 MB); a URL retornada permanece protegida por escopo
do parceiro.

`GET /rentals/catalog/models?make=&year=&vehicle_type=&model=` consulta o vPIC
da NHTSA para sugerir marca/modelo/ano e consulta imagens públicas do Wikimedia
Commons. As URLs retornadas são sugestões (`photo_urls`); o parceiro deve
revisar, substituir ou enviar fotos próprias antes de publicar. A plataforma
não presume que uma imagem externa é licenciada para uso comercial: a fonte e
a atribuição devem ser mantidas junto ao catálogo.

Planos e frota:

- `GET /rentals/companies/{company_id}/plans` lista os planos ativos da
  locadora.
- `POST /rentals/plans` cria um plano com preço diário, semanal/mensal
  opcional, caução, itens incluídos e limite de quilometragem.
- `POST /rentals/reservations` aceita `plan_id`; o preço é calculado no
  backend usando o plano da mesma locadora.
- A resposta da reserva inclui `payment_status` (`pending` ou `paid`), além do
  status operacional (`pending`, `checked_in`, `completed`).
- `GET /rentals/vehicles/{vehicle_id}/maintenance` lista o histórico de
  manutenção em ordem decrescente.
- `POST /rentals/maintenance` registra manutenção, próxima revisão,
  quilometragem, intervalo em km, próximo odômetro, custo, peças substituídas,
  detalhes das peças (`part_details`), fotos (`photo_urls`), incidentes e status.
  `POST /rentals/maintenance/{maintenance_id}/photos` recebe imagens das peças
  em armazenamento privado; o endpoint de leitura exige autenticação e escopo
  do parceiro/cliente relacionado à reserva. Quando `interval_km` e `odometer` são enviados, a API
  calcula `next_due_odometer` automaticamente e atualiza a quilometragem do
  veículo. A operação é restrita ao gestor do parceiro.

Planos, veículos e manutenções permanecem em tabelas próprias do módulo de
locação. Contrato/assinatura digital, cobrança de multas e integração de
pagamento serão blocos posteriores e reutilizarão o serviço central de
pagamentos.

### Cadastro e documento da frota

`POST /rentals/vehicles` aceita, além do catálogo de marca/modelo, `plate`,
`manufacture_year`, `crlv_code`, `renavam` e `chassis`. O campo `year` é
mantido por compatibilidade e é usado como ano de fabricação quando o novo
campo não for informado. `PATCH /rentals/vehicles/{vehicle_id}` permite ao
gestor corrigir os dados sem trocar a unidade/locadora.

`POST /rentals/vehicles/{vehicle_id}/documents/crlv` recebe PDF, JPG ou PNG
de até 30 MB. O arquivo fica em armazenamento privado e nunca é exposto por
URL pública; `GET` no mesmo caminho valida o escopo do gestor/operador ou uma
reserva do cliente antes de retornar o documento. O app apresenta feedback de
carregamento e resultado ao consultar imagens do catálogo público.

Blocos operacionais adicionais:

- `GET /rentals/companies/{company_id}/items` e `POST /rentals/items` mantêm
  o catálogo de itens opcionais da locadora (cadeirinha, tanque, acessórios).
  O cadastro aceita `price_per_day`; quando o cliente seleciona itens, a API
  soma o valor por diária ao total e grava `items_snapshot` dentro de `extras`.
- `PATCH /rentals/items/{item_id}/active?active=true|false` permite ao gestor
  ativar ou suspender um acessório sem apagar o histórico; clientes recebem
  apenas itens ativos.
- `GET /rentals/reservations/{reservation_id}/contract` cria/retorna o termo
  versionado da reserva; `POST .../contract/accept` registra aceite do
  cliente ou do parceiro. O PDF será gerado em etapa posterior, sem expor
  dados de cartão.
- `GET /rentals/fines` lista multas por escopo de usuário/tenant e
  `POST /rentals/fines` registra uma ocorrência vinculada à reserva e ao
  veículo, para cobrança posterior pelo módulo central.
- `GET /rentals/alerts` consolida alertas derivados das tabelas existentes:
  manutenção vencida por data (`maintenance_due`), manutenção próxima/vencida
  por quilometragem (`maintenance_mileage`) e multa pendente (`fine_pending`).
  O alerta de quilometragem aparece até 1.000 km antes do limite e é sempre
  filtrado pelo tenant do parceiro.
  Gestores/operadores recebem somente alertas do próprio tenant e clientes
  apenas multas vinculadas às suas reservas. No MVP o alerta orienta a equipe;
  cobrança automática e WhatsApp ficam para a evolução de notificações.

## Descoberta de serviços no mapa

`GET /parkings/cities?q=` retorna cidades que possuem pelo menos um serviço
ativo (estacionamento, locadora ou guia aprovado). A busca ignora acentos e
retorna a grafia canônica para apresentação. Quando a consulta não encontra
um serviço local, o app consulta o catálogo público de municípios do IBGE
(`servicodados.ibge.gov.br`) e limita as sugestões exibidas a 100 resultados.

`GET /parkings/services/map?city=&service_type=` retorna o índice público de
unidades disponíveis para o mapa. `service_type` aceita `parking`,
`vehicle_rental`, `sports_field`, `tour_guide` e `tourism_company`; omitido, retorna todos os
tipos cadastrados na cidade. Cada item contém `id`, `name`, `city`, `lat`,
`lng`, `service_type`, `available_count`, `is_open`, `rating`,
`established_year`, `operating_hours` e `description`. Ao tocar no marcador,
o app mostra um resumo do parceiro e direciona para a página pública de
serviços do parceiro; a reserva só começa a partir dessa página.

Quando `city` não é informado, a consulta aceita `latitude`, `longitude` e
`radius_km` (padrão de 10 km, máximo de 100 km) para descoberta por proximidade.
No app, o usuário pode escolher um raio de 5, 10, 25 ou 50 km no filtro de
serviços; a localização do usuário é a primeira fonte; a busca manual por cidade
substitui esse filtro e aceita municípios sem estacionamento, incluindo
locadoras e guias.

## Menu online da conveniência

Configuração autenticada por unidade:

- `GET /partners/parking-management/{parking_id}/convenience-menu/settings`
- `PUT /partners/parking-management/{parking_id}/convenience-menu/settings`

Payload:

```json
{
  "menu_enabled": true,
  "cover_charge_enabled": false,
  "cover_charge_required": false,
  "cover_charge": 0,
  "waiter_service_enabled": true,
  "waiter_service_required": false,
  "waiter_service_percent": 10,
  "tips_enabled": true,
  "tip_food_enabled": true,
  "tip_service_enabled": true
}
```

O gestor pode ativar/desativar o menu e as cobranças opcionais. O operador não
altera essa configuração. O catálogo público para QR Code é:

- `GET /partners/parking-management/public-menu/{parking_id}`

Quando o menu está desativado, a API retorna `404`; quando ativo, retorna
somente nome/cidade da unidade, configurações públicas e produtos ativos. Não
são expostos tenant, usuários, caixa ou dados internos.

No Flutter Web, o caminho `/menu/{parking_id}` abre uma página pública de
catálogo que consome esse endpoint, sem passar pelo login. O QR Code exibido
na gestão aponta para esse endereço.

## Comandas da conveniência

- `POST /partners/parking-management/{parking_id}/convenience-orders` cria uma
  comanda aberta com itens e cliente opcional (`customer_user_id` ou
  `customer_name`/`customer_cpf`/`customer_phone`). Couvert, taxa de serviço e
  gorjeta não são cobrados na abertura: são escolhidos no fechamento.
- `GET /partners/parking-management/{parking_id}/convenience-orders?status=open`
  lista comandas abertas, fechadas, pagas ou canceladas.
- `POST /partners/parking-management/{parking_id}/convenience-orders/{id}/close`
  fecha a comanda e registra quem realizou o fechamento. Depois desse estado
  não são aceitos novos itens; o pagamento fica disponível no PDV.
- `POST /partners/parking-management/{parking_id}/convenience-orders/{id}/whatsapp-link`
  gera link web e URL `wa.me` para clientes sem conta.
- `POST /partners/parking-management/{parking_id}/convenience-orders/{id}/pay`
  registra o pagamento de uma comanda previamente fechada com `cash`, `pix`, `credit_card` ou `debit_card`. O payload
  aceita `include_cover`, `include_waiter_service`, `tip_amount`,
  `tip_food_amount` e `tip_service_amount`. A interface usa um seletor simples
  para ativar a gorjeta, valor livre e avaliações. Cobranças marcadas
  como obrigatórias pela gestão são aplicadas automaticamente; gorjeta de
  atendimento exclusiva fica marcada como `tip_split_mode=waiter`, gorjeta de
  cozinha como `company` e a combinação como `split`, para posterior split no
  provedor de pagamentos. No dinheiro, `cash_received` deve ser suficiente e
  `change_amount` é calculado pela API.
- `GET /customer-assets/convenience-orders` lista somente as comandas vinculadas
  ao cliente autenticado, com itens, taxas, gorjeta e forma de pagamento.
- `POST /customer-assets/convenience-orders/{id}/close` permite ao cliente
  encerrar sua própria comanda. A gorjeta só pode ser informada após esse
  fechamento, com avaliações de comida, atendimento e espaço (1 a 5 estrelas).
- `POST /customer-assets/convenience-orders/{id}/claim` associa uma comanda
  criada para convidado ao usuário recém-cadastrado quando CPF ou telefone
  conferirem.

Estados da comanda: `open` (itens podem ser lançados), `closed` (fechada e
aguardando pagamento), `paid` e `cancelled`. `closed_at`, `closed_by_id` e
`closure_source` são persistidos para auditoria. O pagamento recalcula os
totais no servidor e aceita `tip_food_rating`, `tip_service_rating` e
`tip_space_rating`.

O estoque só é baixado no pagamento da comanda. Operadores precisam de turno e
permissão `convenience.sell`; gestores mantêm o controle de catálogo e
configuração. A comanda não substitui a venda finalizada: ela representa o
atendimento aberto e mantém o histórico do cliente.

### Operação sem internet

O PDV mantém uma fila local de comandas pendentes (sem guardar cartão, CVV ou
credenciais de pagamento).
Quando a conexão retorna, a fila deve ser sincronizada usando os mesmos
endpoints, com um identificador local idempotente. O backend continua sendo a
fonte de verdade: itens/estoque só são baixados após confirmação online.

## Aluguel de campos esportivos

Estacionamento, locação veicular e campos esportivos usam o mesmo contrato de
conta parceira e de funcionalidades. A particularidade fica no inventário e
na operação do serviço. Taxas de reserva e afiliações são aplicadas por
`service_type`, com configuração global e override por parceiro.

O módulo usa tabelas próprias (`sports_fields` e
`sports_field_reservations`) e mantém a unidade/tenant como escopo:

- `GET /sports/units/{unit_id}/fields/public` lista campos ativos para clientes;
- `GET/PUT /sports/units/{unit_id}/settings` lê e altera, somente para gestores,
  as regras de aprovação, divisão de pagamento e check-in/checkout da unidade,
  além de `min_duration_minutes` (mínimo de 60) e `time_increment_minutes`
  (passo de escolha, entre 5 e 60 minutos; o padrão é 10). O mesmo contrato
  retorna `payment_methods` e `online_payment_enabled`, centralizando os meios
  aceitos para novas reservas;
- `GET/POST /sports/units/{unit_id}/fields` lista/cria campos para a equipe do
  parceiro; operadores não podem cadastrar ou editar preços;
- `PUT /sports/units/{unit_id}/fields/{field_id}` edita nome, modalidade,
  capacidade, preço, quantidade de quadras/campos equivalentes (`quantity`) e
  bloqueio. A disponibilidade permite até `quantity` reservas sobrepostas do
  mesmo serviço;
- `DELETE /sports/units/{unit_id}/fields/{field_id}` desativa o campo (soft
  delete), preservando reservas e histórico; somente gestores podem usar;
- `GET /sports/units/{unit_id}/calendar?day=YYYY-MM-DD` retorna as reservas do
  dia para a operação;
- `POST /sports/reservations` cria uma reserva com início/fim em UTC e calcula
  o preço no servidor;
- `GET /sports/reservations/me` lista as reservas do cliente;
- `GET /sports/customers/me` retorna a projeção mínima do cliente autenticado
  para preencher automaticamente o titular de uma nova reserva;
- `GET /sports/customers/lookup?cpf=...` consulta somente usuários com papel
  `customer` e retorna uma projeção mínima (`id`, `name`, `cpf`, `email`,
  `phone`) para convites de participantes. Clientes e equipe do parceiro
  podem consultar; nenhum token, senha ou dado de tenant é exposto;
- `POST /sports/reservations/{id}/cancel` cancela uma reserva pendente ou
  confirmada dentro do escopo permitido e marca o pagamento como `cancelled`
  quando ainda não houve pagamento.
- `POST /sports/reservations/{id}/checkin` confirma a chegada do cliente;
- `POST /sports/reservations/{id}/checkout` confirma a saída e finaliza a
  reserva.
- `POST /sports/reservations/{id}/review` registra uma avaliação do atendimento
  e do espaço (1 a 5 estrelas), disponível somente para o cliente dono da
  reserva depois do checkout. A avaliação é única por reserva.
- `GET /sports/reservations/{id}/participants` lista os participantes; a equipe
  do parceiro e o titular veem a lista completa, enquanto cada participante
  convidado vê somente o próprio registro.
- `POST /sports/reservations/{id}/participants` recebe `cpf` e, para um CPF
  ainda não cadastrado, `name`, `email` e `phone` (opcional). O backend procura
  somente usuários com papel `customer`, cria o pré-cadastro quando necessário,
  divide o valor igualmente e retorna a mensagem de notificação. O CPF não pode
  repetir na mesma reserva.
- `POST /sports/reservations/{id}/participants/{participant_id}/resend-activation`
  é restrito à equipe do parceiro e reenvia o link de primeiro acesso, válido
  por 48 horas, para um cliente pré-cadastrado. Retorna `email_sent` e
  `activation_url` para compartilhamento via WhatsApp; nunca retorna senha.
- `GET/POST /sports/reservations/{id}/teams` lista ou salva a escalação de cada
  participante (`team`, `role`, `position`, `is_reserve`). Apenas o titular ou a
  equipe da unidade pode editar.
- `GET /sports/reservations/{id}/skills` lista avaliações persistidas e
  `POST /sports/reservations/{id}/skills` registra uma nota secreta de 1 a 10;
  somente participantes da reserva podem avaliar outro participante, uma vez
  por habilidade, após a partida.
- `POST /sports/reservations/{id}/pay` confirma um pagamento simulado para
  homologação (`pix`, `credit_card`, `debit_card` ou `cash`). Para pagamento
  total, registra o método na reserva; para pagamento dividido, recebe também
  `participant_id` e opcionalmente `transaction_number`, registra o método e a
  transação no participante e só confirma a reserva quando todos os
  participantes estiverem pagos. A integração Mercado Pago substituirá esse
  endpoint na próxima fase.

Check-in e checkout de campos são confirmações simples, sem fotos ou vistoria.
O cliente pode confirmar a própria reserva; gestor/administrador/operador do
parceiro também pode operar reservas dentro do tenant da unidade. A sequência de status é `pending|confirmed` → `checked_in`
→ `completed`; cada transição registra data/hora UTC e o usuário que realizou a
ação (`checked_in_by_id`/`checked_out_by_id`).

A API rejeita sobreposição de horários no mesmo campo, registra o status
`pending` e deixa o pagamento preparado para a integração central. As telas
Flutter `SportsFieldBookingPage` oferece o atalho para
`SportsFieldReservationsPage`, onde o cliente consulta suas reservas e confirma
chegada/saída. `SportsFieldOperationsPage` cobre o calendário operacional do
parceiro.

Tipos de espaço suportados no catálogo inicial: `society`, `football`,
`futsal`, `basketball`, `volleyball`, `footvolley`, `beach_tennis` e `tennis`.
O seed de homologação cria um parceiro esportivo em Valença/BA com um exemplo
de cada modalidade, gestor, operador e escala para testes manuais.

## Locação veicular — ciclo de reserva

- `POST /rentals/reservations` recebe `company_id`, `vehicle_id`, `start_date`,
  `end_date`, `protection_code` (`basic`, `intermediate` ou `premium`),
  `payment_mode` (`full` ou `reservation_fee`) e `terms_accepted=true`.
  O plano comercial é resolvido automaticamente pelo grupo do veículo; a
  locadora configura as proteções em `protection_options`, com preço diário e
  descrição. O valor da proteção é multiplicado pelas diárias e compõe o
  total da reserva.
- Quando a chamada é feita por operador/gestor da unidade, a reserva já nasce
  com a decisão da locadora (`approval_status=approved`); não há etapa de
  aceite da própria locadora. A etapa seguinte é o registro manual do
  pagamento e depois contrato/check-in.
- `POST /rentals/reservations/{id}/pay` mantém o nome por compatibilidade, mas
  nesta fase apenas registra a forma/modalidade escolhida e devolve
  `payment_status=method_registered`. Não há pagamento de homologação, link,
  QR Code, retenção, confirmação nem repasse antes da integração autenticada.
- `POST /rentals/reservations/{id}/cancel` cancela reservas pendentes ou
  confirmadas e libera o veículo quando não houve check-in. O serviço registra
  `cancelled_fee_amount`: antes de 72 horas da retirada não há taxa; dentro de
  72 horas a taxa de reserva (quando existente) fica registrada para o fluxo
  de estorno/análise;
- `POST /rentals/reservations/{id}/confirm` permite ao operador confirmar uma
  reserva cuja taxa de reserva foi paga, antes do check-in;
- `POST /rentals/reservations/{id}/payment-confirmation` é o registro manual
  usado pelo operador/gestor no atendimento assistido. Ele não exige aceite
  adicional do parceiro: recebe `method`, `payment_mode`, `installments` (1–24
  para cartão de crédito), e opcionalmente `surcharge_percent` ou
  `surcharge_amount` (nunca os dois). O valor efetivamente recebido e o valor
  de cada parcela são gravados no snapshot financeiro da reserva.
- A resposta da reserva inclui `payment_total_amount`,
  `payment_surcharge_percent`, `payment_surcharge_amount`,
  `payment_installments` e `payment_installment_amount`. Para reservas sem
  confirmação manual, `payment_total_amount` permanece zero e o total
  comercial continua em `final_total`.
- `POST /rentals/checkin` só aceita reservas `confirmed` com pagamento integral
  ou taxa de reserva paga; ao confirmar a retirada, o valor retido é liberado
  para o parceiro (`payment_hold_status=released`);
- `POST /rentals/checkout` finaliza reservas em `checked_in` e devolve o veículo
  à frota disponível.

O registro acima não executa cobrança. A integração Mercado Pago deverá
confirmar o pagamento de modo autenticado, sem alterar o contrato da tela.

## Serviços turísticos

- `GET /tourism/units?city=` lista serviços turísticos ativos, opcionalmente
  filtrados por cidade.
- O tipo `tourism_company` é exibido ao cliente como **Agência de turismo**.
  Uma unidade pode publicar passeios náuticos, terrestres, aéreos e passagens;
  cada oferta mantém sua capacidade, fotos, questionário e disponibilidade.
- `GET /parkings/services/map` retorna `partner_id` em cada marcador. O app
  usa esse identificador para abrir a página consolidada e exibir todos os
  serviços do mesmo parceiro, mesmo quando são módulos diferentes.
- Os marcadores turísticos usam `latitude`/`longitude` da unidade para
  participar da busca por raio, além da busca por cidade.
- `POST /tourism/units` cria a unidade do parceiro com os dados comuns do
  cadastro (`name`, `responsible_name`, `document_type`, `document_number`,
  `address`, `street`, `number`, `neighborhood`, `postal_code`, `city`,
  `latitude`, `longitude`, `description`, `whatsapp_phone`, `logo_url`,
  `accepts_affiliates`, `operating_hours` e `parent_unit_id`). A configuração específica do módulo começa depois
  desse cadastro.
- A unidade também expõe `reservation_fee_mode` (`none`, `fixed` ou `percentage`),
  `reservation_fee_value` e `allow_operator_unpaid_confirmation`. A política é
  configurada pelo gestor em `PUT /tourism/units/{unit_id}/reservation-policy`.
- `GET /tourism/units/{unit_id}/offers` lista passeios ativos.
- `GET /tourism/offers/{offer_id}/availability?month=MM&year=AAAA` retorna a
  capacidade restante por data; datas com valor `0` devem ser exibidas como
  fechadas e oferecer entrada na lista de espera.
- `POST /tourism/offers` cria uma oferta com `name`, `description`, `price`,
  `pricing_mode` (`per_person` ou `per_reservation`),
  `duration_minutes`, `capacity_per_day`, `photos`, `questionnaire` e a
  política opcional `reservation_fee_mode`/`reservation_fee_value`. Quando a
  oferta usa `none`, vale a política da unidade; `none` em ambos deixa a taxa
  livre para o operador informar no atendimento. O transporte é opcional:
  `fleet_ids` vazio exige `capacity_per_day` explícita; com transportes, a
  capacidade é calculada pela soma de passageiros de cada item. `provider_type`
  é `own` ou `partner`; ofertas parceiras exigem `provider_name` e
  `agency_commission_per_person`. A comissão também pode ser informada em
  ofertas próprias; quando omitida em uma oferta própria, mantém-se a regra
  legada de considerar o valor integral como receita da agência. O saldo por
  pessoa é repassado ao executor e a comissão da agência é copiada para cada
  reserva. `itinerary` é uma lista de pontos com `name`/`label`, `address` e
  `estimated_minutes`, permitindo exibir o endereço de cada parada.
- `POST /tourism/reservations` recebe `offer_id`, `scheduled_date`,
  `party_size`, `answers`, `passengers` e `booking_mode` (`agent`, `reservation`, `pay`,
  `pre_reservation` ou `waitlist`). Operadores/gestores também podem informar
  `customer_user_id`. Para cliente, `reservation`/`pay` representam a reserva
  normal e `agent` é exclusivamente o passeio particular via WhatsApp;
  `pre_reservation` é rejeitado para clientes. Para equipe, a criação e o
  registro do pagamento são uma jornada contínua, sem aprovação adicional.
  `reservation`, `pay` e `pre_reservation` criam `pending_payment` com o total
  calculado. `waitlist` cria a solicitação em fila quando a capacidade está
  esgotada. O retorno inclui a mensagem e `whatsapp_url`.
- `GET /tourism/reservations` lista as solicitações do cliente ou, para o
  parceiro, as solicitações do tenant em ordem mais recente.
- `POST /tourism/reservations/{id}/confirm` recebe `amount` e
  `payment_mode` (`full` ou `partial`), passando a reserva para
  `pending_payment`.
- `POST /tourism/reservations/{id}/payment-intents` registra somente a forma
  de pagamento e o valor pretendido. Não devolve QR Code/link nem confirma a
  reserva. `POST /tourism/reservations/{id}/pay` está bloqueado para clientes
  até que a confirmação autenticada do provedor seja integrada.
- `POST /tourism/reservations/{id}/payment-confirmation` é exclusivo da equipe
  do parceiro no MVP e registra a conciliação manual (`method`, `amount` e,
  para maquininha, `transaction_reference`). Pagamento integral muda
  `payment_status` para `paid` e `status` para `confirmed`; quando a unidade
  configurou uma taxa, o pagamento que atingir `reservation_fee_amount` também
  confirma a reserva e o saldo permanece pendente. Sem qualquer valor pago, a
  resposta identifica `reservation_state: pre_reservation`; com a taxa mínima
  paga, `reservation_state: reservation`.
- CPFs são normalizados para a busca e não podem ser repetidos dentro da mesma
  reserva. O endpoint `GET /tourism/customers/lookup?cpf=` retorna apenas a
  projeção mínima do cliente para o formulário da equipe.
- Operadores autorizados podem usar `PATCH /tourism/reservations/{id}/amount`
  para ajustar o preço. O valor não pode ficar abaixo do piso de desconto
  configurado; acréscimos são permitidos e ficam na agência. A resposta inclui
  `provider_payout_amount` e `agency_commission_amount`.
- `GET /tourism/commissions/report` retorna também `provider_total` e, em cada
  item, `provider_payout`/`agency_commission`, além das comissões de operador e
  afiliado.
- A divisão financeira de uma oferta parceira usa o valor publicado como venda
  (`agreed_amount`), o repasse congelado ao executor (`provider_payout_amount`)
  e a margem da agência (`agency_commission_amount`). Comissões percentuais de
  operador/afiliado usam a margem da agência; comissões fixas permanecem no
  valor configurado. Em uma venda própria, a margem é o valor integral.
- `financial_received_amount` é o snapshot usado no Financeiro Pro. Enquanto
  o pagamento é manual no estabelecimento, ele registra o valor efetivamente
  recebido (bruto). Quando Mercado Pago/um provedor autenticado confirmar o
  pagamento pelo app, o snapshot passa a registrar somente a margem da agência
  em ofertas parceiras (por exemplo, venda R$ 900, repasse R$ 700, receita
  ServiceHub/agência R$ 200). `financial_recognition_mode` identifica
  `manual_gross`, `app_margin` ou `app_own_sale`.

## Departamento pessoal (RH)

- `GET /partners/hr/vacation-plans` lista planos de férias do tenant; operador
  vê apenas os próprios planos.
- `POST /partners/hr/vacation-plans` recebe `operator_id`, `start_date`,
  `end_date` e `notes`. Apenas gestor cria planos e períodos sobrepostos são
  rejeitados.
- `GET /partners/hr/attendance?operator_id=` lista registros de ponto. O
  filtro de outro operador exige perfil gestor.
- `POST /partners/hr/attendance` registra `checkin` ou `checkout` com
  `service_type`, `service_unit_id`, latitude/longitude e horário oficial de
  Brasília. O registro é vinculado ao operador e ao tenant.

Lançamentos do livro caixa (`/partners/financial/entries`) exigem uma conta
financeira ativa (Caixa principal, Banco, Pix etc.). O nome da conta é
registrado como snapshot e retorna nas consultas. Também aceitam
`service_type` e `service_unit_id`, separando lançamentos de locadora, quadras
e demais módulos sem reutilizar `parking_id`.

Locadoras e serviços turísticos aceitam `operating_hours` (objeto por dia da
semana) no cadastro. O campo é persistido como JSON para manter o mesmo
contrato de funcionamento usado pelo estacionamento.

## Seed de homologação

O reset atual também cria os administradores `luisrigaud@gmail.com`,
`rigaudpinheiro@gmail.com` e `joselitocp@hotmail.com`, além dos parceiros de
homologação `This is Morro`, `Lolli Turismo` e `Associação Atlética Ituana`.
Todos os usuários de demonstração usam a senha temporária `123456` no ambiente
local/homologação.

O seed atual cria clientes sem reservas para que os cenários sejam executados
manualmente: `cliente@parkhere.test`, `cliente2@servicehub.test` e
`cliente3@servicehub.test`, todos com senha `123456`, veículo e cartão de
teste mascarado. Também cria parceiros aprovados dos módulos de estacionamento,
locação, campos/quadras, serviços turísticos e guias, com unidades principais
no endereço de Valença informado na homologação. Reservas não são criadas pelo
seed; cada reserva deve ser criada durante o teste. Cada empresa operacional
recebe as contas financeiras demonstrativas `Caixa principal` e `Carteira PIX`,
além de centros de custo automáticos, para que entradas e saídas possam ser
testadas imediatamente.
### Turismo — número curto de reserva

`POST /tourism/reservations` retorna `reservation_number` (formato `SH-XXXXXXXX`) para comunicação e QR Code. O UUID `id` permanece interno. A mensagem de WhatsApp usa nome do cliente, passeio, data, quantidade e esse número curto; nunca expõe o UUID.

Gestores e operadores do parceiro também podem criar a reserva informando
`customer_user_id`; clientes continuam criando para a própria conta.

### Turismo — passageiros, embarque e intenção de pagamento

`POST /tourism/reservations` e `POST /tourism/reservations/{id}/participants`
validam cada passageiro antes de persistir: nome completo somente com letras
(3–160 caracteres), CPF com dígitos verificadores, data de nascimento em
`dd/mm/aaaa` ou ISO, telefone brasileiro quando informado e e-mail opcional
válido. O telefone do primeiro passageiro é obrigatório quando a equipe cria a
reserva sem um cliente já associado.

Cada participante aceita `email` opcional e `life_vest_requested`. O pedido de
colete pode ser atualizado pelo titular autenticado com:

```http
PATCH /tourism/reservations/{reservation_id}/participants/{participant_id}/life-vest
{ "life_vest_requested": true }
```

Cada saída concreta tem `departure_number` (`PS-AAAAMMDD-XXXXXX`), separado do
`reservation_number` (`SH-XXXXXXXX`). Assim uma reserva de grupo pode conter
vários passageiros, enquanto várias saídas/embarcações do mesmo passeio no
mesmo dia mantêm suas próprias capacidades.

`GET /tourism/reservations/{id}/details` retorna uma projeção mínima para a
tela de detalhes: passeio, fotos, itinerário, instruções de embarque, saída,
passageiros, total, pago, restante e intenções de pagamento. Para cliente,
não inclui comissões, taxa da plataforma, dados de outros tenants nem contexto
operacional interno. Equipe autorizada recebe somente o contexto operacional
da própria unidade.

`POST /tourism/reservations/{id}/payment-intents` aceita `method`, `amount` e
`transaction_reference` opcional. No MVP este contrato registra somente a
forma preferida; não gera QR, link ou cobrança, e nunca confirma pagamento.
Nenhum número de cartão ou CVV é aceito por este contrato.

Cada passeio pode definir `max_discount_percent`. Gestor pode ajustar uma
pré-reserva com `PATCH /tourism/reservations/{id}/amount`; operador só recebe
essa possibilidade quando o perfil inclui
`tourism.reservations.edit_amount`, que começa desabilitado por padrão. O
backend rejeita preço fora do intervalo autorizado e rejeita ajuste após o
primeiro pagamento.

Operadores podem ser autorizados em qualquer módulo pelo gestor usando
`GET/PUT /partners/operators/{operator_id}/service-units`. O payload usa
`service_type` e `service_unit_id`; assim unidades de turismo, locação e
outros módulos não dependem da tabela legada de estacionamentos.

### Central de reservas

`GET /reservations/central?page=1&page_size=5|15|30&service_type=...` agrega
reservas de estacionamento, locação, campos/quadras e turismo, ordenadas pelas
mais recentes. O retorno contém `items`, `page`, `page_size` e `total`, sempre
limitado ao cliente autenticado. Cada item pode conter `customer` (titular) e
`participants` (participantes vinculados), além de `payment_status`,
`payment_method`, `amount`, `starts_at` e `ends_at`. Esses dados alimentam a
visão segura do cliente; informações operacionais, comissões, manutenção e
anotações internas nunca são retornadas pela central.

`GET /auth/me` retorna os dados mínimos do usuário autenticado (`id`, `name`,
`email`, `phone` e `cpf`). O app usa esse contrato para preencher o titular em
novas reservas turísticas sem permitir que o cliente altere a própria
identidade; passageiros adicionais seguem a busca por CPF e o pré-cadastro
existente.

### Frota e inventário de turismo

- `GET /tourism/units/{unit_id}/fleet` lista embarcações/veículos ativos da
  unidade, incluindo capacidade de passageiros, tripulação e tanque em litros.
- `POST /tourism/fleet` (gestor) cadastra um item da frota. O campo
  `fuel_capacity_liters` limita os abastecimentos posteriores.
- `GET /tourism/units/{unit_id}/inventory` lista o estoque operacional (por
  exemplo, gasolina) e `POST /tourism/inventory` cadastra itens, unidade de
  medida, quantidade e estoque mínimo.
- `POST /tourism/fleet/{fleet_id}/fuel` registra abastecimento e baixa o item
  de combustível correspondente no estoque. O sistema rejeita quantidade
  acima da capacidade do tanque ou do estoque disponível.
- `POST /tourism/reservations/{id}/checkin` (operador/gestor) confirma o
  embarque e recebe `fuel_liters_used`; o registro fica vinculado à reserva e
  à frota para conferência operacional.

As ofertas podem informar `fleet_id`, `fuel_liters_per_trip` e
`crew_capacity`. A disponibilidade diária continua sendo calculada pela
`capacity_per_day` da oferta e exibida no calendário do cliente.

`PUT /tourism/units/{unit_id}/commissions` configura aceite de afiliados e
comissões de afiliado e operador, cada uma como porcentagem ou valor fixo.
`GET /tourism/commissions/report` apresenta totais destinados à empresa,
operadores e afiliados para reservas confirmadas.

`GET /tourism/offers/{offer_id}/affiliate-link?affiliate_code=LP001` gera um
link compartilhável da oferta preservando o código do afiliado. A resposta
inclui `link`, `message` e `whatsapp_url`; o código também segue no texto da
indicação e deve ser persistido na reserva quando o cliente concluir a compra.

`GET /partners/financial-summary` também retorna o bloco `tourism`, com
reservas pagas, pré-reservas, cancelamentos, faturamento, comissões de
afiliados/operadores e receita líquida do módulo turístico.

### Serviço de lava-jato

- `GET /car-wash/units?city=` lista unidades ativas para a cidade selecionada.
- `GET /car-wash/units/{unit_id}/services` lista serviços e preços por porte
  (`small`, `medium`, `large`, `truck`).
- `POST /car-wash/units` e `POST /car-wash/services` são operações do gestor;
  a unidade usa o cadastro comum, horário de funcionamento e permissões dos
  demais módulos. Não há planos de estacionamento: cada serviço define preço
  por tipo de veículo e duração opcional.
# Escalas de unidades turísticas

`POST /partners/shifts` e `POST /partners/shifts/suggest` aceitam `service_type: "tourism_company"` (ou `tourism`), `tourism_unit_id` e não exigem `parking_id`. A unidade deve pertencer ao tenant do gestor e o operador deve estar associado a ela em `operator_service_assignments`. A resposta de escala inclui `tourism_unit_id`, preservando `parking_id` para o módulo de estacionamento e `rental_company_id` para locação.

### Vendas da agência e navegação operacional

`GET /partners/me` inclui o booleano `requires_shift` do usuário autenticado.
Para operador com `requires_shift: false`, `service_units` é composto pelas
unidades explicitamente associadas ao usuário, sem exigir um turno ativo. Para
quem exige turno, o perfil continua expondo somente as unidades do turno em
andamento.
`GET /tourism/units?mine=true` limita o catálogo da equipe à sua agência.
`POST /tourism/reservations` aceita `customer_cpf` no atendimento da equipe como alternativa ao ID do cliente cadastrado. O servidor registra o vendedor autenticado. Reservas antigas preservam a autoria desconhecida.
`GET /tourism/sales` retorna uma lista com número da reserva, data, passeio, vendedor, participantes, situação da reserva, situação do pagamento e valor acordado. O gestor vê a agência e o operador recebe apenas suas vendas. O valor acordado pode incluir valores ainda a receber.

O relatório `GET /tourism/commissions/report` aceita filtros opcionais `start` e `end` (datas do passeio) e inclui o nome do vendedor nas linhas pagas. No dashboard, `tourism_insights.operators` e `.affiliates` agrupam quantidade e valor das reservas pagas no período.

A operação consulta `GET /tourism/offers/{offer_id}/departures/{dia}/stops` para obter as etapas registradas e usa POST na mesma rota com `{"label":"Ilha das Pedras"}` para registrar o ponto atual. A escrita exige embarque iniciado na saída. Operadores precisam estar vinculados à unidade. O registro representa a posição informada pela equipe.

### Passageiros e pagamento pendente em turismo

Os passageiros são persistidos individualmente em `tourism_reservation_participants`.
Isso permite que operadores diferentes adicionem passageiros à mesma reserva sem
perder a autoria da venda nem a comissão correspondente.

- `POST /tourism/reservations/{id}/participants` é exclusivo da equipe da
  agência. Recebe `passengers` (nome, data de nascimento, CPF e telefone) e
  `affiliate_code` opcional. O endpoint valida a capacidade antes de incluir
  as pessoas e devolve um `payment_intent` persistido com o valor pendente.
- A inclusão não confirma cobrança. Enquanto o provedor de pagamento não
  retornar confirmação autenticada, a reserva permanece em
  `pending_payment` e os passageiros ficam com `payment_status: pending`. A
  equipe pode confirmar manualmente pelo endpoint de conciliação documentado
  acima; só então o pagamento integral garante a vaga.
- `GET /tourism/reservations` passa a retornar a lista de passageiros com o
  respectivo estado de pagamento e vendedor. Dados das reservas antigas em
  `answers.passengers` permanecem legíveis para compatibilidade.

Ao criar uma reserva com `booking_mode: "pay"`, a resposta retorna um registro
de forma de pagamento com `id`, `status: "payment_method_registered"`,
`method`, `amount` e `external_reference`. `qr_code` e `checkout_url` são
`null` até a integração Mercado Pago. O payload aceita `payment_method`
(`pix`, `credit_card`, `debit_card` ou `in_person`); o cliente não chama um
endpoint de confirmação diretamente. O painel operacional usa a confirmação
manual após conferir o recebimento.

`POST /tourism/reservations/{id}/payment-intents` permite ao cliente dono da
reserva ou à equipe autorizada gerar uma nova intenção, com:

```json
{"method":"pix","amount":220.0}
```

`amount` é opcional e, se informado, não pode ultrapassar o saldo pendente.
Ao registrar a forma, o servidor grava `payment_mode: partial` se o valor for
menor que o saldo; caso contrário grava `full`. Isso não liquida nem confirma
a reserva. O endpoint nunca recebe PAN ou CVV e cria um registro em
`tourism_payment_intents` exclusivamente para auditoria e futura conciliação.
Com Mercado Pago, a reserva só poderá mudar para `confirmed` pela confirmação
autenticada do provedor/webhook.

### Saídas e lotação por embarcação

Uma oferta turística descreve o produto (por exemplo, **Volta à Ilha**). A
saída é a execução específica com data/hora, embarcação/veículo e lotação
própria. Isso permite vender várias saídas do mesmo passeio no mesmo dia.

- `POST /tourism/departures` é restrito a gestor e recebe `offer_id`,
  `departure_at`, `fleet_id` opcional, `capacity` e `notes` opcional.
- `GET /tourism/offers/{offer_id}/departures?start=YYYY-MM-DD&end=YYYY-MM-DD`
  devolve as saídas abertas com `remaining` calculado pelo servidor.
- `POST /tourism/reservations` aceita `departure_id`; quando informado, data
  e capacidade são calculadas a partir da saída selecionada, não da capacidade
  geral do passeio.

#### Frota própria e de parceiros

`POST /tourism/fleet` aceita `ownership_type` (`owned` ou `partner`). Para
`partner`, `partner_name` é obrigatório e `partner_contact` é opcional. Isso
permite cadastrar embarcações de parceiros sem misturar sua titularidade com a
frota própria da agência.

Ao criar um passeio, `POST /tourism/offers` aceita `fleet_ids`, a lista dos
veículos próprios e parceiros autorizados a operar aquela oferta. Uma saída
(`POST /tourism/departures`) precisa usar um veículo desta lista; o servidor
rejeita qualquer outro. A reserva sempre aponta para uma saída concreta, logo
para a embarcação/veículo que terá sua lotação reduzida. A resposta de saídas
inclui `fleet_name`, `fleet_ownership_type` e `fleet_partner_name` para a
equipe e o cliente escolherem conscientemente o transporte disponível.

Para atendimento sem cliente previamente cadastrado, o titular não precisa
informar um ID interno: o primeiro passageiro precisa de contato, e a reserva
pode ficar sem `customer_user_id` até que a pessoa crie/associe sua conta.
`promotion_code` e `affiliate_code` são campos distintos por passageiro.

### Operação de saída turística

Uma saída pode ter um operador responsável em `POST /tourism/departures` por
meio de `operator_id`. O gestor supervisiona todas as saídas do tenant; o
operador só pode acessar e concluir uma saída que esteja atribuída a ele.

- `GET /tourism/departures/{departure_id}/operation` devolve saída, passeio,
  itinerário, frota, participantes, pagamentos, check-ins, ocorrências e
  últimos pontos informados.
- `POST /tourism/departures/{departure_id}/vehicle-checkin` registra a
  vistoria inicial com **exatamente cinco** fotos, itens marcados, combustível
  antes/abastecido, horímetro/odômetro e observações. Não há finalização sem
  essa vistoria.
- `POST /tourism/departures/{departure_id}/photos` recebe uma imagem de até
  12 MB para a vistoria ou ocorrência. O endpoint exige a mesma autorização
  operacional da saída.
- `POST /tourism/departures/{departure_id}/scan` recebe
  `{ "participant_code": "TP-..." }`, valida o código daquela saída e grava
  o check-in do participante. O endpoint individual
  `POST /tourism/departures/{departure_id}/participants/{participant_id}/checkin`
  fornece o mesmo fallback manual.
- `POST /tourism/departures/{departure_id}/position` recebe `label`,
  `latitude` e `longitude` opcionais; a posição é uma atualização explícita
  da equipe, sem rastreamento em segundo plano.
- `POST /tourism/departures/{departure_id}/incidents` recebe descrição,
  fotos e reserva opcional. `POST /tourism/departures/{departure_id}/finish`
  só conclui quando a vistoria existe e todos os participantes confirmados
  fizeram check-in.

O contrato de `GET /partners/financial-summary` agora isola rigorosamente o
`service_type`: um filtro turístico não inclui estacionamento, e vice-versa.
Ele continua devolvendo blocos independentes `parking`, `rental`, `tourism`,
`convenience` e `consolidated`. A tela Financeiro Pro usa esses blocos em abas
separadas; `GET /tourism/commissions/report?start=&end=` alimenta a aba de
comissões com filtros de período compartilhados.

### Comprovante de pagamento turístico

`POST /tourism/payment-intents/{intent_id}/proof` recebe `multipart/form-data`
com `file` em JPG, PNG ou PDF (até 10 MB). O comprovante fica associado à
intenção e à reserva, mas **não altera** `payment_status` nem confirma a
reserva. A confirmação continua exclusiva do provedor/webhook ou de uma
conciliação administrativa auditável. O arquivo é acessível apenas ao cliente
da reserva e à equipe autorizada da respectiva unidade.

Leitura automática de valor, pagador e recebedor requer OCR e validação
humana em etapa posterior; o MVP não infere nem confirma pagamento a partir
da imagem enviada.

### Cartão de embarque turístico

`POST /tourism/departures/{departure_id}/participants/{participant_id}/boarding-pass`
é emitido pela equipe autorizada ou pelo próprio cliente para o seu passageiro.
Emite uma credencial web de 24 horas
para um passageiro, devolvendo `boarding_url`, `qr_payload`, `expires_at` e,
quando houver telefone, `whatsapp_url`. O QR contém somente a URL com token
opaco; CPF, e-mail, telefone, pagamento e outros dados pessoais não integram
o código. O banco guarda apenas o hash do token em
`tourism_reservation_participants`, permitindo revogação por nova emissão.

Se o passageiro informou e-mail, a emissão tenta enviar a mensagem; falha de
SMTP não invalida a credencial e fica indicada por `email_sent: false`. A
validação definitiva do QR continua no endpoint operacional da saída.
Quando houver e-mail, a mensagem inclui o anexo `cartao-embarque.pdf` em formato
imprimível; o aplicativo também oferece o mesmo cartão digital com QR Code. A
resposta inclui `pdf_filename` apenas como referência do anexo enviado.

Cada unidade turística possui `checkin_method`: `qr`, `geolocation` ou `manual`.
No modo QR, a leitura usa `POST /tourism/departures/{departure_id}/scan`; no
modo geolocalização, o check-in individual recebe `latitude` e `longitude` e
exige proximidade de até 200 metros da unidade. O modo manual não exige código.

### Tokens de notificação

`POST /notifications/devices` registra ou atualiza o token do dispositivo do
usuário autenticado. O corpo contém `token`, `platform` (`android`, `ios`,
`web` ou `unknown`), `app_version` e `device_label` opcionais. O mesmo token
pode ser associado novamente ao usuário após reinstalação; o registro anterior
é reativado. `DELETE /notifications/devices/{token}` desativa o dispositivo.
O cadastro é provider-neutral e não envia mensagens enquanto `PUSH_ENABLED` for
`false`.
`POST /notifications/test` é restrito ao superadministrador e envia uma
notificação de teste para os tokens ativos de um usuário. O retorno informa a
quantidade entregue; tokens rejeitados permanentemente pelo FCM são
desativados automaticamente.

### Taxa de reserva da locação veicular

`POST /rentals/plans` e `GET /rentals/companies/{company_id}/plans` incluem:

```json
{
  "reservation_fee_mode": "percentage",
  "reservation_fee_value": 50,
  "reservation_fee_percent": 50
}
```

- `reservation_fee_mode` aceita `percentage` ou `fixed`.
- Em `percentage`, `reservation_fee_value` é aplicado ao total da reserva;
  para compatibilidade, planos antigos continuam usando
  `reservation_fee_percent` quando `reservation_fee_value` é zero.
- Em `fixed`, o valor é cobrado uma única vez e nunca ultrapassa o total da
  reserva.

O valor calculado é congelado em `reservation_fee_amount` na reserva. Políticas
de cancelamento/reembolso permanecem exibidas antes do aceite e serão
parametrizadas em uma etapa própria, com validação jurídica das regras do CDC;
o app não deve prometer retenção automática fora das condições informadas ao
cliente.

### Cadastro e contatos

`POST /auth/customer-signup` e `POST /partners/signup` aceitam os campos de
contato abaixo, normalizados no servidor:

```json
{
  "phone": "+55 (75) 99999-0000",
  "phone_is_whatsapp": true
}
```

- O aplicativo exibe seletor de país (Brasil como padrão) e máscara local; a
  API remove a máscara e normaliza números brasileiros antes de verificar a
  unicidade.
- `phone_is_whatsapp` registra que aquele contato também pode receber as
  comunicações operacionais pelo WhatsApp.
- CPF/CNPJ aceitam máscara no request e são persistidos apenas como dígitos.

### Locadora: reserva criada pela equipe

`GET /rentals/customers/search?query={texto}` pesquisa um cliente existente
para uma reserva criada por gestor ou operador. Exige três caracteres e expõe
somente `id`, `name`, `email`, `phone` e `cpf`; clientes não podem consultar
esse endpoint.

`POST /rentals/reservations` aceita `customer_user_id` somente para criação
pela equipe da locadora. O campo é obrigatório para gestor/operador e o backend
valida que o destinatário é um cliente ativo. O operador é limitado à locadora
atribuída (ou à sua escala ativa); isso vale também para empresas, frota,
reservas, check-in, checkout e contrato. O aceite do cliente não é presumido
quando a equipe cria a reserva.

No atendimento da locadora, o campo `extras.booking_kind` identifica a intenção
do operador (`reservation` ou `pre_reservation`). Ambos os registros são salvos
sem etapa de aceite do parceiro: `reservation` abre o registro de pagamento
imediatamente; `pre_reservation` apenas mantém a solicitação para pagamento
posterior. A equipe pode transformar a pré-reserva no fluxo operacional sem
passar por uma aprovação adicional.

O mesmo request aceita `protection_code` e `extras.item_ids`. A API valida a
proteção configurada pela locadora, calcula o valor diário dos opcionais e
congela os itens selecionados em `extras.items_snapshot` para preservar o
resumo financeiro da reserva.

No aceite do contrato, `role=customer` só pode ser enviado pela sessão do
cliente. `role=partner` registra o aceite da locadora e
`role=customer_on_site` registra o aceite presencial colhido pela equipe no
momento da retirada; nenhum deles é aplicado automaticamente ao criar a
pré-reserva.

O check-in da locação é dividido em duas etapas. A equipe chama
`POST /rentals/checkin` com cinco fotos do veículo (laterais, frente, fundo e
painel); essa vistoria não altera a reserva para `checked_in`. Em seguida, a
equipe ou o próprio cliente chama `POST /rentals/reservations/{id}/checkin-face`
com uma foto JPG/PNG dentro da moldura facial. A segunda etapa valida o
consentimento, registra a evidência e só então libera o veículo e altera a
reserva para `checked_in`. O cliente não recebe acesso à etapa de vistoria.

### Locadora: cadastro assistido, evidências e primeiro acesso

`POST /rentals/customers` cria ou reaproveita o cliente para uma locadora.
Exige autenticação de gestor/operador atribuído (ou administrador) e recebe:

```json
{
  "company_id": "uuid-da-locadora",
  "name": "Nome completo do cliente",
  "cpf": "000.000.000-00",
  "email": "cliente@exemplo.com",
  "phone": "+55 (75) 99999-9999",
  "phone_is_whatsapp": true,
  "cnh_number": "01234567890",
  "face_capture_consent": true
}
```

Resposta mínima:

```json
{
  "user_id": "uuid-do-cliente",
  "name": "Nome completo do cliente",
  "has_cnh_document": false,
  "has_live_face_photo": false,
  "identity_capture_consent": true,
  "account_created_now": true,
  "onboarding_delivery": "activation_link_email"
}
```

Os arquivos não trafegam em JSON:

- `POST /rentals/companies/{company_id}/customers/{customer_id}/verification/live-face`
  recebe `multipart/form-data` com `file` JPG/PNG até 8 MB.
- `POST /rentals/companies/{company_id}/customers/{customer_id}/verification/cnh`
  recebe `multipart/form-data` com `file` PDF/JPG/PNG até 15 MB.
- `GET /rentals/companies/{company_id}/customers/{customer_id}/verification/{kind}`
  tem leitura autenticada e aceita `kind=live-face|cnh`.

`POST /auth/password/activate-first-access` recebe `activation_token` e
`new_password`. O token é de uso único, expira em 48 horas e não é um token de
sessão. A API nunca retorna nem envia uma senha provisória.

### Afiliados: serviços aprovados e métricas

O perfil `affiliate` é distinto de `tour_guide`: não cria passeios, não usa
escala, ponto, caixa ou operação de parceiros. A relação de indicação é por
serviço, nunca pelo tenant do afiliado.

`GET /partners/affiliate/links` retorna somente serviços que foram vinculados
ao usuário autenticado por `affiliate_service_links`:

```json
[
  {
    "id": "link-uuid",
    "status": "approved",
    "service_type": "tourism_company",
    "service_unit_id": "unit-uuid",
    "name": "ServiceHub Passeios Valença",
    "description": "Passeios e experiências turísticas.",
    "city": "Valença",
    "commission_type": "percentage",
    "commission_value": 10,
    "affiliate_code": "AF-VAL-001",
    "reservation_url": "/services/tourism_company/unit-uuid?affiliate=AF-VAL-001&ref_link=link-uuid"
  }
]
```

`reservation_url` abre a página inicial do serviço do parceiro, e não uma tela
operacional. O cliente preserva `affiliate` e `ref_link` até criar a reserva;
o backend valida que o vínculo está aprovado antes de registrar a comissão.

`GET /partners/affiliate/dashboard` devolve agregados mínimos para a página de
indicações: `affiliate_code`, `approved_services`,
`confirmed_reservations`, `commission_to_receive` e `link_clicks`. O endpoint
não expõe dados operacionais, dados pessoais ou tokens de parceiros.

### Remuneração de operadores

`PUT /partners/operators/{operator_id}/compensation` é restrito ao gestor do
tenant e atualiza os dados usados pela folha:

```json
{
  "commission_type": "percentage",
  "commission_value": 5,
  "salary_amount": 2200
}
```

`commission_type` pode ser `percentage` (0 a 100) ou `fixed`; o valor fixo é
interpretado na moeda do tenant. O operador nunca pode alterar o próprio
salário/comissão. A resposta retorna o perfil atualizado e a alteração fica
disponível para os relatórios de comissões e folha de pagamento.

### Turismo: capacidade derivada da frota

`POST /tourism/offers` aceita `fleet_ids`. Quando uma ou mais embarcações,
veículos ou aeronaves são selecionados, `capacity_per_day` é calculada no
backend como a soma de `passenger_capacity` dos transportes ativos da unidade;
um valor enviado pelo cliente não pode ultrapassar essa capacidade. Para
passeios sem transporte cadastrado, `capacity_per_day` continua sendo informado
manualmente. Isso mantém a disponibilidade do calendário consistente com a
frota real.

### Financeiro: lançamento associado a funcionário

`POST /partners/financial/entries` aceita `employee_id` opcional. O gestor pode
usá-lo em despesas de salário, comissão ou outro débito relacionado a um
operador/gestor do próprio tenant. A API valida o vínculo do funcionário e
retorna `employee_id` e `employee_name`; lançamentos sem funcionário continuam
válidos para despesas gerais.

### Turismo: busca de cliente e clonagem de passeio

`GET /tourism/customers/lookup?cpf=00000000000` é restrito a operador, gestor
ou administrador, consulta somente usuários com perfil `customer` e retorna
apenas os campos necessários para o formulário de reserva (`id`, `name`, `cpf`,
`email` e `phone`). Quando não encontrado, a resposta é
`{ "found": false, "customer": null }`; o CPF não é incluído em logs.

`POST /tourism/offers/{offer_id}/clone` é restrito ao gestor e recebe:

```json
{ "name": "Volta à ilha - embarcação Céu Azul", "fleet_ids": ["fleet-uuid"] }
```

O backend exige outro transporte em relação ao passeio original, valida que os
transportes pertencem à unidade e calcula novamente `capacity_per_day` pela
soma das capacidades selecionadas. O clone preserva descrição, itinerário,
fotos, preço e regras do passeio, mas não copia reservas ou saídas.

### Onboarding compartilhado de clientes

Reservas criadas por operador em qualquer módulo usam o mesmo onboarding de
cliente. O CPF é consultado primeiro; se já existir, a conta é vinculada. Se
não existir e houver e-mail, uma conta `customer` é criada com credencial
temporária aleatória, `must_change_password=true` e expiração em 48 horas. O
cliente recebe somente um link de primeiro acesso por e-mail; a senha nunca é
retornada pela API nem registrada em logs. Participantes sem e-mail podem ser
salvos como dados da reserva e completar o cadastro posteriormente.

### Locação: taxas e comissões congeladas na reserva

`POST /rentals/reservations` aceita `affiliate_code` opcional. O código é
validado contra um vínculo de afiliado aprovado para a locadora; códigos
inválidos não geram comissão. A reserva grava os snapshots
`affiliate_commission_amount` e `operator_commission_amount`, além das taxas
`customer_fee_amount`, `establishment_fee_amount` e `platform_fee_amount`.
Esses valores só entram como comissão a pagar quando `payment_status` passa a
`paid` (ou ao valor efetivamente recebido no fluxo parcial), evitando alterar
histórico quando a configuração do parceiro mudar.

`GET /partners/financial-summary` expõe na seção `rental` as chaves
`affiliate_commissions` e `operator_commissions`; em `consolidated` expõe
`total_platform_fees`, `total_commissions`, `total_affiliate_commissions` e
`total_operator_commissions`. Os filtros `service_unit_id` e
`rental_company_id` continuam isolando matriz/filial.
# Turismo — campos comerciais da oferta (ad4e5f6a7b8c)

`POST /tourism/offers` mantém `price` como preço de venda e aceita, além dos
campos existentes, `partner_cost_per_person`, `passage_price`,
`transfer_price`, `attraction_price` e `passage_qr_payload`. Em ofertas de
parceiro, se `agency_commission_per_person` não for informado, a margem é
calculada como `price - partner_cost_per_person`; o custo nunca pode superar o
preço de venda. `duration_minutes` continua sendo inteiro na API; o aplicativo
exibe e converte o formato `HH:MM`.

As taxas globais padrão de reserva são 1% para o cliente e 3% para o parceiro,
representadas por `reservation_customer` e `reservation_partner`. Locação e
turismo também usam os pares específicos `*_customer`/`*_partner`, herdando
1%/3% quando não houver sobrescrita do parceiro.

# Seed demo e administração de usuários de parceiros

`python -m app.scripts.seed_demo` recria o catálogo e inclui somente nos
parceiros demo reservas concluídas de estacionamento, turismo, quadras e
locação, além de vendas concluídas de conveniência. O seed de homologação,
`python -m app.scripts.seed_homologation`, recria o mesmo catálogo sem
reservas, locações ou vendas, deixando os parceiros de homologação prontos
para testes manuais.

`POST /admin/platform-fees/partners/{tenant_id}/users` permite ao
administrador criar um gestor ou operador vinculado ao parceiro. O corpo é:

```json
{
  "name": "Operador Demo",
  "email": "operador@example.com",
  "phone": "75999990000",
  "role": "operator",
  "commission_type": "percentage",
  "commission_value": 5,
  "salary_amount": 1800,
  "requires_shift": false
}
```

O usuário nasce `is_active=false`, recebe credencial temporária com validade de
48 horas e deve ser ativado no menu de equipe. A resposta devolve a senha
temporária uma única vez para entrega segura pelo administrador; ela não é
persistida em texto claro nem incluída em logs. O endpoint exige perfil de
administrador e limita gestores a quatro por parceiro.

## Publicação de parceiros no mapa

`PATCH /admin/platform-fees/partners/{tenant_id}/map-visibility` controla a
publicação pública do parceiro sem alterar suas reservas ou seu status
operacional. Recebe `{ "is_visible": true|false }` e retorna
`{ "tenant_id": "...", "is_map_visible": true|false }`. Apenas
administradores podem alterar esse campo. Parceiros suspensos nunca são
retornados no mapa, mesmo que a publicação esteja marcada como visível.

## Taxas canônicas de reserva

Toda reserva utiliza exatamente duas linhas administrativas sobre a mesma base
da reserva:

- `reservation_customer`: 1% acrescido ao total apresentado ao cliente;
- `reservation_partner`: 3% contabilizado como taxa devida pelo parceiro.

Os módulos podem manter nomes históricos (`tourism_customer`,
`vehicle_rental_partner` etc.) no snapshot para compatibilidade, mas esses
nomes herdam as duas taxas canônicas. Um override explícito por parceiro ou
unidade tem precedência sobre a taxa global; ele não cria uma terceira taxa.

`reservation_fee_amount` (quando configurado pela locadora/agência) é o valor
da entrada/garantia comercial. A taxa administrativa de 3% do parceiro é
calculada sobre o valor total da reserva, lançada uma única vez na criação ou
no primeiro pagamento e não é cobrada novamente no saldo restante. O mesmo
vale para o 1% do cliente. Relatórios devem exibir separadamente a garantia, a
taxa de 1% do cliente e a taxa de 3% do parceiro, evitando dupla cobrança. O
snapshot permanece imutável para preservar a conciliação histórica.

As mensalidades das funcionalidades contratadas pelo parceiro (Financeiro,
RH, Dashboard, Conveniência etc.) são cobranças recorrentes independentes e
não substituem nem repetem a taxa por reserva.
## Build metadata

`GET /app/version` is public and returns `{version,
minimum_supported_version, update_required}`. Web and mobile clients may use it
to display an update notice; it does not expose secrets or user data. The server
version is controlled by `SERVICEHUB_VERSION` and the Flutter build version by
`pubspec.yaml`/`--build-name` and `--build-number`.
### Tourism reservations (homologation flow)

`POST /tourism/reservations` treats `booking_mode=reservation`/`pay` as a
customer reservation awaiting payment confirmation. Customers cannot submit
`pre_reservation`; the customer-only particular-tour path uses
`booking_mode=agent` and creates a WhatsApp pre-reservation. Operators and
managers may submit `reservation` or `pre_reservation` and complete the flow
without an approval step. Staff CPF lookup is global by exact CPF because
customer accounts are shared across partner tenants.

### Atribuição de indicação

Links públicos carregam `affiliate` e `ref_link`. O cliente não precisa digitar
o código: ao criar a reserva, `ref_link` é validado contra um vínculo aprovado
do afiliado com o módulo e o backend grava `affiliate_link_id` e o código
efetivo na reserva. Assim a indicação continua atribuída mesmo quando o código
foi esquecido. O código digitado continua disponível para links compartilhados
fora da plataforma; nunca é aceito sem validação do vínculo aprovado.

### Serviços opcionais de campos e quadras

`GET /sports/units/{unit_id}/extras/public` retorna os adicionais ativos para a
página pública. A gestão usa `GET/POST/PUT/DELETE /sports/units/{unit_id}/extras`.
Cada item possui `name`, `description`, `pricing_mode` (`fixed` ou `hourly`) e
`price`. A criação de reserva aceita `extra_service_ids`; o servidor calcula a
duração em horas, soma itens por hora ou fixos, grava `extra_amount` e devolve
`extras` no resumo. Os adicionais são sempre validados dentro da unidade para
evitar inclusão de serviço de outro parceiro.

O calendário diário possui uma referência web em
`sports-partner-day-reservations.html`; a versão mobile reutiliza a tela Flutter
existente. Em telas estreitas,
devem trocar o mês por uma faixa semanal; filtros, solicitações e reservas
continuam na mesma ordem, com “Nova reserva” em ação flutuante.

### Operação de reservas esportivas

- O titular (cliente autenticado ou participante titular de uma reserva criada
  pela equipe) pode adicionar participantes e editar a escalação até o horário
  de início; depois do horário de início, ou quando a reserva estiver
  `completed` ou `cancelled`, a API retorna `409` e permite apenas
  consulta/check-in/out e avaliação.
- O endpoint de participantes pode ser consultado pelo titular ou por qualquer
  participante da própria reserva. A equipe do parceiro mantém acesso à unidade.
- O check-in do titular é registrado manualmente no dia; o check-in dos demais
  participantes é opcional. Ao consultar o calendário ou `GET /sports/reservations/me`,
  reservas em `checked_in` cujo horário final já passou são finalizadas
  automaticamente (`completed`, com `checked_out_at` igual ao fim agendado).
- Após registrar o pagamento, o Flutter recarrega participantes e o resumo da
  reserva exibindo o novo status; o indicador de carregamento permanece visível
  durante a consulta para evitar uma tela aparentemente desatualizada.

### Central de reservas do cliente

`GET /reservations/central` reúne as reservas do cliente em todos os módulos.
Além do titular, reservas esportivas em que o cliente é participante e reservas
turísticas cujo CPF consta na lista de passageiros também aparecem. Cada item
retorna um número curto (`EST-`, `LOC-`, `ESP-` ou o número turístico existente)
para apresentação; o UUID continua restrito ao uso técnico. A tela Flutter
encaminha reservas de locação para a lista/detalhes da locadora e reservas
esportivas para seus detalhes próprios.

### Locação: identificação da unidade

Os endpoints de locação usam o `rental_companies.id` como `company_id`. Para
links antigos que ainda enviam o `tenant_id`, a API resolve o tenant somente
quando existe uma única locadora ativa naquele tenant (como BP
Empreendimentos). Se houver duas ou mais locadoras/filiais, o `company_id`
concreto passa a ser obrigatório para evitar uma reserva na unidade errada.

### Locação: aceite e contrato

Reservas de veículos não possuem uma etapa de aceite da locadora: uma reserva
criada por cliente ou equipe fica `approved` quando o veículo está disponível.
O pagamento ocorre antes da retirada. O contrato é criado com as condições
publicadas da unidade (`contract_text` ou o texto padrão, além do PDF anexado)
e recebe o aceite final do cliente por `POST /rentals/reservations/{id}/contract/accept`
com `role=customer`/`customer_on_site`, ou pela captura facial do check-in.
O aceite da locadora não é mais necessário para liberar o veículo.

### Configuração comum da unidade

`GET /partners/service-units/{service_type}/{unit_id}/settings` retorna os
dados comuns da unidade (`name`, `address`, `city`, `latitude`, `longitude`,
`operating_hours`, `accepts_affiliates` e `is_map_visible`).

`PUT` no mesmo recurso aceita o mesmo objeto e exige gestor do parceiro ou
administrador. `service_type` pode ser `parking`, `vehicle_rental`, `tourism`,
`sports_field` ou `car_wash`; o backend resolve a tabela de unidade correta e
mantém inventário e operação específicos de cada módulo. A tela não altera
tarifas, veículos, passeios ou reservas: isso continua nas telas de gestão e
operação do respectivo módulo.

### Autenticação no Swagger

O login continua sendo `POST /auth/login` com JSON `{email, password}`. A
resposta contém `access_token`. Para testar as rotas protegidas no Swagger,
clique em **Authorize** e cole somente esse token no esquema **Bearer** (sem
repetir `Bearer`). Não são necessários `client_id` ou `client_secret`.

O cadastro de dispositivo em `POST /notifications/devices` grava o token FCM
associado ao usuário autenticado. O usuário precisa conceder a permissão no
Chrome/Android antes do teste administrativo.

### Central de notificações

- `GET /notifications?unread_only=true|false` lista as notificações persistidas
  do usuário autenticado, incluindo `title`, `body`, `type`, `read` e
  `created_at`.
- `POST /notifications/{notification_id}/read` marca uma notificação como lida.
- Ao criar uma reserva turística ou esportiva, o backend grava a notificação
  para gestores e operadores da unidade e tenta entregá-la por FCM quando
  `PUSH_ENABLED=true`. A central continua funcionando mesmo quando o aparelho
  estiver offline e receberá os eventos ao sincronizar.

### Comandas e cardápio da conveniência

`POST /partners/{parking_id}/convenience-orders` e o contrato genérico
`POST /partners/service-convenience/{service_type}/{unit_id}/convenience-orders`
aceitam `customer_user_id`, `customer_name`, `customer_cpf`, `customer_phone`,
`table_name` (opcional) e `reservation_id` (opcional). Uma comanda pode ser
criada sem mesa e sem reserva, mas sempre retorna esses campos para que o caixa
consiga identificar o contexto.

Clientes autenticados podem criar a própria comanda por
`POST /customer-assets/convenience-orders/create/{parking_id}`. Visitantes sem
conta permanecem em modo somente leitura no QR Code. A equipe pode consultar
`GET /partners/parking-management/{parking_id}/convenience-orders?customer_cpf=`
e acrescentar produtos à mesma comanda com
`POST /partners/parking-management/{parking_id}/convenience-orders/{order_id}/items`.

Fechar uma comanda muda seu status para `closed`/aguardando pagamento; apenas o
endpoint de pagamento a transforma em `paid` e registra a venda. O frente de
caixa lista comandas fechadas para pagamento. O protótipo do fluxo está em
`docs/prototypes/convenience/convenience-menu-day.html` e
`docs/flows/convenience-menu-day.md`.

