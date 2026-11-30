# Fluxo do serviço de locação veicular

> O atendimento presencial com criação/validação de cliente está detalhado em
> [rental-assisted-reservation.md](flows/rental-assisted-reservation.md).

## Estrutura do parceiro

Locação é um serviço/unidade do parceiro, não uma funcionalidade separada. O
parceiro utiliza os mesmos cards de gestão do estacionamento (usuários,
financeiro, caixa, afiliados e funcionalidades contratadas). Apenas a gestão
específica muda para a frota: categorias/grupos, veículos, planos, proteções,
acessórios e manutenção.

## Gestão do serviço

1. O gestor abre **Gestão do serviço**.
2. Em **Categorias**, cria ou bloqueia grupos (carro, moto, bicicleta etc.).
3. Em **Configuração da locadora**, define a taxa de reserva, cancelamento,
   proteções básica (obrigatória), intermediária e premium com preço diário.
4. Em **Acessórios**, cadastra itens opcionais disponíveis para reservas.
5. Em **Cadastrar veículo**, associa marca/modelo/ano, categoria, diária,
   documentos e quilometragem.
6. Em **Revisões e manutenção**, registra peças, custo, fotos e intervalo de
   quilometragem. O card do veículo sinaliza revisão próxima ou vencida.

## Cliente: reserva e pagamento

1. O cliente escolhe a locadora e visualiza veículos disponíveis para o
   período escolhido.
2. Ao reservar um veículo, informa retirada/devolução (data e hora), proteção,
   acessórios e aceita os termos.
3. A API calcula diárias, proteções e taxas da plataforma para cliente e
   parceiro. O valor é persistido em `base_amount`, `customer_fee_amount`,
   `establishment_fee_amount`, `final_total` e `platform_fee_snapshot`.
4. O app abre imediatamente **Pagamento da reserva**. O cliente pode pagar o
   total ou apenas a taxa de reserva configurada pela locadora.
5. Pagamento integral: `payment_status=paid` e `status=confirmed`.
6. Taxa de reserva: `payment_status=reservation_fee_paid`, `status=pending` e
   pagamento retido até a confirmação da equipe da locadora.

## Operação da locadora

1. O gestor ou operador abre **Reservas e operação**.
2. Reservas com taxa paga aparecem para análise; o operador confirma ou
   cancela. A confirmação muda o status para `confirmed` e mantém o veículo
   reservado.
3. Na retirada, registra check-in, quilometragem e observações. O status muda
   para `checked_in` e o veículo é liberado ao cliente.
4. Na devolução, registra checkout, quilometragem final e ocorrências. O status
   muda para `completed` e o veículo volta a `available`.

## Cancelamento e taxas

- Reservas pendentes/confirmadas podem ser canceladas antes do check-in.
- Dentro da janela de 72 horas antes da retirada, a taxa de reserva paga é
  registrada em `cancelled_fee_amount`; fora dela, o valor elegível é zero.
- O serviço registra taxas da plataforma separadamente para cliente e parceiro;
  o painel administrativo define os percentuais ou valores globais.

## Permissões

- Cliente: cria e paga suas reservas e aceita o contrato.
- Operador: consulta reservas da unidade autorizada, confirma, cancela,
  registra check-in e checkout.
- Gestor: tudo do operador, além de frota, categorias, planos, acessórios,
  manutenção, usuários e configurações da unidade.
- Administrador da plataforma: supervisiona taxas, funcionalidades e dados
  multi-tenant.

## Configuração do serviço

Locação é um módulo de serviço, não uma conta paralela. Em “Adicionar
serviço” o gestor escolhe Locação de veículos e abre a configuração específica:
frota, grupos comerciais, acessórios, texto do contrato, regras de confirmação e
cancelamento e limite de operadores (dois por serviço). O check-in pode exigir
geolocalização quando essa opção estiver ativa; quando desativada, a equipe
confirma manualmente no local. A tela de operação (reservas, check-in e
checkout) é separada da gestão (frota, preços e regras).

> A diária pertence ao veículo. Grupos são somente categorias comerciais e não
> devem voltar a ser uma segunda fonte de preço para a reserva.
