# Fluxos de reservas — campos e quadras

Este documento descreve o fluxo único usado pelo cliente, operador e gestor. A
diferença é apenas quem inicia a reserva e quais permissões de gestão aparecem.
O pagamento continua simulado até a integração com o provedor.

## Cliente — pagamento total

```mermaid
flowchart LR
  A[Seleciona data] --> B[Escolhe horário e campo]
  B --> C[Confirma titular logado]
  C --> D[Resumo: campo, descrição, início, fim e valor]
  D --> E[Pagamento total]
  E --> F{Método}
  F -->|PIX| G[QR e código copia e cola]
  F -->|Cartão| H[Dados do cartão]
  F -->|Estabelecimento| I[Taxa mínima configurada]
  G --> J[Reserva confirmada]
  H --> J
  I --> J
  J --> K[Minhas reservas]
```

## Cliente — pagamento dividido

```mermaid
flowchart TD
  A[Cria reserva] --> B[Adiciona participantes por CPF]
  B --> C{CPF encontrado?}
  C -->|Sim| D[Convocação enviada]
  C -->|Não| E[Pré-cadastro + envio por WhatsApp/e-mail]
  D --> F[Participante aceita]
  E --> F
  F --> G[Cada participante recebe uma ordem individual]
  G --> H[Cada um paga sua parte]
  H --> I{Todos pagos?}
  I -->|Não| J[Pagamento pendente por participante]
  I -->|Sim| K[Reserva confirmada]
```

## Operador/gestor — pagamento total

```mermaid
flowchart LR
  A[Calendário de reservas] --> B[Nova reserva]
  B --> C[Seleciona data, horário e campo]
  C --> D[Busca titular por CPF]
  D --> E{Cliente existe?}
  E -->|Não| F[Pré-cadastro: nome, e-mail e contato]
  E -->|Sim| G[Exibe dados do cliente]
  F --> H[Resumo]
  G --> H
  H --> I[Pagamento total]
  I --> J[Operador registra método e transação]
  J --> K[Reserva confirmada sem aprovação adicional]
```

## Operador/gestor — pagamento dividido

```mermaid
flowchart TD
  A[Nova reserva] --> B[Inclui participantes]
  B --> C[Busca CPF e cria pré-cadastro quando necessário]
  C --> D[Divide o valor igualmente]
  D --> E[Lista nomes e status de convocação]
  E --> F[Pagar individualmente]
  F --> G{Método}
  G -->|PIX| H[QR/copia e cola + WhatsApp]
  G -->|Cartão/débito| I[Registro de transação]
  G -->|Estabelecimento| J[Registro presencial]
  H --> K[Atualiza participante]
  I --> K
  J --> K
  K --> L{Todos pagos?}
  L -->|Não| M[Reserva pendente]
  L -->|Sim| N[Reserva confirmada]
```

## Estados de participante

- `Convocação enviada`: cliente já existe e recebeu o convite.
- `Pré-cadastro pendente`: dados foram registrados, mas o cliente ainda não
  ativou a conta; a equipe pode reenviar por WhatsApp.
- `Pagamento pendente`: convite aceito, aguardando a ordem individual.
- `Pago`: ordem individual quitada; quando todos estiverem pagos, a reserva é
  confirmada.
- `Cancelado`: participante cancelou a participação; o titular pode remover ou
  substituir.
- `Removido`: o titular removeu o participante; o status não é alterado para
  `cancelado` porque a ação foi do titular.
- `Não aceito`: o participante rejeitou a convocação; o titular pode remover ou
  substituir.
- `Reserva cancelada`: o titular cancelou a reserva; todos os participantes ficam com status `cancelado` e
  recebem notificação de cancelamento. resevas com status `pago` nao sao reembolsadas automaticamente, o titular deve solicitar o credito para uma proxima reserva ou solicitar reembolso ao parceiro. O parceiro pode aprovar ou negar o reembolso, dependendo da política de cancelamento configurada.
