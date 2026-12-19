# Cardápio do dia e pedidos

```mermaid
flowchart LR
  A[Gestor abre Cardápio do dia] --> B[Escolhe hoje ou dia da semana]
  B --> C[Adiciona produto do estoque]
  C --> D[Define setor: bar ou cozinha]
  D --> E[Publica disponibilidade]
  E --> F[Cliente abre menu na reserva/comanda]
  F --> G[Pedido entra na fila]
  G --> H[Bar e cozinha recebem seus itens]
  H --> I[Garçom acompanha e entrega]
  I --> J[Caixa fecha comanda e registra venda]
```

Uma comanda sempre exibe cliente (ou cliente padrão), mesa opcional e reserva
opcional. Fechar a comanda não registra pagamento automaticamente: ela passa para
**aguardando pagamento** no frente de caixa. Após o pagamento vira venda e pode
gerar comprovante não fiscal; a transmissão fiscal ficará atrás do mesmo botão
quando o módulo fiscal for habilitado.
