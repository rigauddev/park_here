# Arquitetura

> Modelo de conta, módulos/unidades e separação entre configuração, gestão e
> operação: [servicehub-model.md](architecture/servicehub-model.md).

O inventário atual de tabelas, relações e o plano seguro para substituir nomes
legados estão em [servicehub-data-model.md](architecture/servicehub-data-model.md).

## Estrutura Atual

```text
parkhere_backend/
  app/
    core/          # config, seguranca, database, email, sms, MFA
    db/            # base SQLAlchemy
    modules/
      auth/        # cadastro/login/MFA
      tenants/     # estacionamentos como tenants
      users/       # usuarios e papeis
  alembic/         # migrations

parkhere_user_app/
  lib/
    core/          # tema, rotas, servicos compartilhados
    features/
      auth/
      parking_search/
      reservation/
      payments/
      checkin_checkout/
```

## Backend

Stack atual:

- FastAPI.
- SQLAlchemy async.
- Alembic.
- MySQL.
- JWT/MFA em evolucao.

As regras e transições de reserva estão em [reservation-lifecycle.md](reservation-lifecycle.md). Os IDs de domínio são UUID técnicos; eles não autorizam acesso por si só nem devem ser trocados sem uma migration coordenada de chaves estrangeiras e contratos.

Modulos recomendados para o MVP:

- `parkings`: unidade, endereco, geolocalizacao, capacidade, status.
- `parking_spots`: vagas fisicas/logicas, tipo e disponibilidade.
- `pricing`: planos, regras por hora/diaria/mensal.
- `services`: servicos adicionais e precos.
- `partners`: cadastro de estabelecimentos parceiros, tipo de servico, status documental e vistoria.
- `partner_documents`: documentos pessoais, alvara, comprovantes e anexos.
- `platform_fees`: taxas por categoria, servico, parceiro ou plano.
- `promotions`: divulgacao de hoteis, restaurantes, turismo e ofertas locais.
- `reservations`: pre-reserva, reserva, expiracao, cancelamento.
- `sessions`: check-in, checkout, eventos e valores finais.
- `payments`: transacao, status, provedor e conciliacao.
- `incidents`: ocorrencias reportadas pelo usuario ou operador.
- `rentals`: módulo de locação veicular com empresas/unidades, veículos
  alugáveis, reservas e registros de check-in/checkout. Usa `tenant_id` e
  `user_id` para isolamento e não reutiliza a tabela `vehicles` dos clientes.
  O hub de serviços trata `rentals`, `parkings` e guia como módulos equivalentes;
  uma relação opcional de matriz/filial é organizacional e não mistura tabelas.

`operator_work_shifts` mantém `parking_id` para compatibilidade e aceita também
`rental_company_id` + `service_type=vehicle_rental`. Assim o mesmo operador pode
ser escalado para uma unidade de locação sem transformar a locadora em um
estacionamento nem duplicar o fluxo de autenticação.

## App Flutter

Padrao atual:

- Riverpod para estado.
- Features por dominio.
- Services locais para API/calculo.
- Modelos por feature.

Direcao:

- Tela inicial deve ter seletor de idioma PT-BR/EN e escolha Cliente/Parceiro.
- Trocar mocks por chamadas API mantendo os mesmos modelos quando possivel.
- Centralizar contratos JSON no `ApiService`.
- Manter regras puras em services testaveis.
- Evitar regras de negocio irreversiveis em widgets.

## Eventos De Dominio

Eventos importantes:

- `reservation.created`
- `reservation.expired`
- `reservation.confirmed`
- `checkin.requested`
- `checkin.validated`
- `checkout.requested`
- `checkout.completed`
- `payment.authorized`
- `payment.failed`
- `spot.availability_changed`

Projetar V2 para novos metodos de validacao:

- `manual`
- `app_qr`
- `gate_operator`
- `license_plate`
- `face_recognition`

## Dividas Tecnicas Observadas

- `AuthService` usa funcoes/imports que nao aparecem no arquivo lido (`select`, `verify_password`, criacao/verificacao de tokens, `jwt`, `settings`, `SMSService`).
- `verify_mfa` no router passa um objeto `MFARequest`, mas o service espera `mfa_token` e `code`.
- Campo `firt_name` parece typo de `first_name`; corrigir exige migration cuidadosa.
- Comparacoes de perfil devem usar `UserRoleEnum`; `SUPER_ADMIN` e `PARTNER_MANAGER` sao papeis distintos.
- App Flutter ainda usa mocks para estacionamentos e pagamento.
- Ha arquivos gerados no workspace atual (`build/`, `Pods/`, `__pycache__`) que nao devem entrar em Git.

## Estado Atual Da Gestao

Implementado parcialmente:

- Backend possui `tenants`, `users`, papel `PARTNER_MANAGER` para gestores de parceiro, `SUPER_ADMIN` para admin master e cadastro inicial de estacionamento em `/auth/register-parking`.
- Backend possui `parkings` e `parking_services` para listar estacionamentos e servicos no app.
- Seed cria admin de estacionamento, cliente, estacionamentos, servicos e carteira de teste.

Ainda falta:

- App/painel de parceiro.
- Cadastro de parceiro por tipo de servico.
- Upload/gestao de documentos.
- Fluxo de vistoria.
- Gestao de taxas administrativas.
- Divulgacao de hoteis, restaurantes e turismo.

## Endpoints Separados

Direcao definida:

- Cliente: `/customers/signup`, carteira, veiculos, documentos do motorista e reservas.
- Parceiro: `/partners/signup`, perfil do estabelecimento, documentos, vistoria, servicos, taxas e divulgacao.
- Auth: `/auth/login`, MFA e emissao de tokens.

### Parceiros e unidades

`parkings` permanece como o agregado de unidades de estacionamento, que é o produto principal do MVP. Os demais parceiros (guia, hotel, restaurante, lava-jato e transporte) usam `partner_profiles` e módulos de serviços; não é necessário renomear a tabela agora. A evolução deve criar agregados próprios por categoria e manter a relação com o parceiro, evitando misturar inventário de vagas com serviços de outros segmentos.

Estacionamento, locação veicular e locação de campos/quadras são tipos de
serviço equivalentes dentro do painel do parceiro. A conta compartilha cards,
permissões, taxas de reserva, afiliações, caixa e funcionalidades contratáveis;
cada serviço mantém seu inventário e sua tela operacional específica. O perfil
de afiliados é transversal e a comissão é congelada na reserva concluída.

### Conveniência por serviço

O catálogo de conveniência usa `service_type` + `service_unit_id` e não fica
acoplado à tabela `parkings`. O estacionamento mantém as rotas legadas, enquanto
locadoras e campos/quadras usam o contrato genérico. O módulo de afiliados/guia
fica fora desse catálogo. Produtos, comandas, vendas e configurações continuam
isolados por unidade e podem ser consolidados no Financeiro por origem.

### Caixas e conciliação

O caixa operacional do estacionamento e o caixa do PDV de conveniência são
sessões e livros separados, com permissões, abertura/fechamento e auditoria
próprios. Isso evita misturar recebimentos de reservas com vendas de produtos e
permite que cada operador feche somente o caixa do turno em que trabalha. O
Financeiro e o dashboard consolidam os dois por origem (`parking` e
`convenience`) e também oferecem filtros por unidade, período e origem.

### Perfis, auditoria e observabilidade

As roles continuam identificando o escopo de autenticação (`customer`, parceiro
ou administrador), mas as permissões operacionais vêm do perfil associado ao
usuário. Os perfis de parceiro e de gestão do app podem ser personalizados;
alterações são soft delete e não removem o histórico. Ações administrativas e
de perfil registram ator, alvo, estado anterior e estado posterior em
`admin_audit_logs`.

A API emite uma linha JSON por requisição com método, rota, status e duração.
Em homologação local isso aparece no Docker; na VPS, o CloudWatch Agent pode
coletar stdout/stderr do container e enviar para CloudWatch Logs. O MVP não
embute credenciais AWS: a instância deve usar uma IAM Role com permissão mínima
`logs:CreateLogStream`, `logs:PutLogEvents` e `logs:DescribeLogStreams`.
## Serviços por conta

Uma conta parceira pode publicar vários módulos de serviço. O primeiro é a
matriz e os seguintes são filiais, inclusive quando o tipo muda. A gestão
comum (usuários, financeiro, escalas, taxas e dashboard) permanece na conta;
cada módulo mantém tabelas e regras próprias. Atualmente há estacionamento,
locação veicular, campos/quadras, guia/afiliados e serviços turísticos.
### Serviços e unidades

O tenant representa a conta do parceiro e pode possuir uma ou mais unidades
de serviço. Cada módulo mantém sua tabela específica (`parkings`,
`rental_companies`, `sports_fields` e `tourism_units`), com `tenant_id` e
metadados de matriz/filial quando aplicável; não se mistura frota, vagas ou
ofertas em uma tabela polimórfica. O primeiro serviço cadastrado é a matriz e
os seguintes são filiais do mesmo tenant. O perfil e o drawer apenas compõem
as unidades ativas para montar a gestão e o operacional do tipo correto.

Conveniência é um entitlement por tenant/unidade: o catálogo tem
`default_is_enabled=false`, e o painel administrativo pode habilitar ou
desabilitar a funcionalidade. No MVP, o POS e o catálogo são suportados por
estacionamento, locação veicular e campos/quadras; turismo, guia e lava-jato
não devem exibir um atalho que ainda não possui endpoint de unidade compatível,
e o perfil de afiliado nunca opera conveniência. O seed de homologação libera
automaticamente a funcionalidade nos módulos suportados para que o QA possa
testar o fluxo completo; parceiros reais continuam bloqueados até a compra ou
liberação pelo painel administrativo.
