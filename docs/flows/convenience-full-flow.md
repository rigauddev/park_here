# Fluxo completo da conveniência

```mermaid
flowchart TD
  A[Gestor: Produtos cadastrados] --> B[Nome, descrição, foto, preço e setor]
  B --> C[Cardápio do dia / dia da semana]
  C --> D[Seleciona produtos cadastrados]
  D --> E[Publica bar e cozinha]
  F[Cliente abre menu na reserva/comanda] --> G[Seleciona itens]
  G --> H[Envia pedido]
  H --> I[Fila do garçom]
  H --> J[Fila do bar]
  H --> K[Fila da cozinha]
  I --> L[Entrega e atualização da comanda]
  J --> L
  K --> L
  L --> M[Fecha comanda]
  M --> N[Frente de caixa: pagar]
  N --> O[Venda e comprovante]
```

O modo local funciona na rede interna: o servidor local mantém catálogo,
comandas e fila quando a internet cai; sincronização, notificações externas e
transmissão fiscal ficam pendentes até a conexão voltar.
