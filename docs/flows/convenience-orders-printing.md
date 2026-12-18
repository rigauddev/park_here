# Fluxo de pedidos, comandas e impressão

```mermaid
flowchart TD
  A[Operador abre o caixa] --> B[Seleciona produtos]
  B --> C{Informar cliente?}
  C -- Não --> D[Cliente padrão do parceiro]
  C -- Sim --> E[CPF + buscar]
  E --> F{Cliente encontrado?}
  F -- Sim --> G[Associar cliente e reserva]
  F -- Não --> H[Nome, telefone, e-mail opcional]
  H --> I{Marcar pré-cadastro?}
  I -- Sim --> J[Criar pré-cadastro e enviar ativação]
  I -- Não --> K[Somente registro da venda]
  D --> L[Confirmar pagamento]
  G --> L
  J --> L
  K --> L
  L --> M[Gerar cupom de registro]
  M --> N{Transmitir cupom fiscal?}
  N -- Não --> O[Imprimir/enviar cupom não fiscal]
  N -- Sim --> P[Transmitir após pagamento]
  B --> Q[Comanda digital]
  Q --> R[Separar itens: bar/cozinha]
  R --> S[Enviar fila do bar]
  R --> T[Enviar fila da cozinha]
  S --> U[Impressora do bar]
  T --> V[Impressora da cozinha]
```

Regras: a transmissão fiscal só aparece após pagamento concluído; o cliente
não informado usa o cliente padrão; pedidos permanecem associados à comanda e,
quando houver, à reserva do cliente.
