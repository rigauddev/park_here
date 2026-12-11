# Fluxo do módulo de campos e quadras

```mermaid
flowchart TD
  A[Parceiro > Gestão do serviço] --> B[Configurar dados, horários e política de aprovação]
  B --> C[Criar/editar/excluir campo]
  D[Cliente > Página pública do parceiro] --> E[Selecionar data]
  E --> F[Selecionar horário disponível]
  F --> G[Adicionar titular e participantes por CPF]
  G --> H{Reserva recorrente?}
  H -- Não --> I[Pagamento titular ou divisão entre participantes]
  H -- Sim --> J[Solicitação para aprovação do parceiro]
  J --> I
  I --> K[Reserva pendente de pagamento]
  K --> L[Pagamento individual ou total]
  L --> M[Reserva confirmada]
  M --> N[Times, posições e avaliações após o jogo]
  O[Operador/Gestor > Reservas] --> P[Calendário + reservas do dia + solicitações]
  P --> Q[Nova reserva assistida]
  Q --> G
  R[Operador > Monitor] --> S[Quadras ativas, horário e contagem regressiva]
```

## Regras

- Uma reserva sempre tem um titular e pode conter vários participantes.
- CPF é consultado antes de abrir o cadastro; usuário existente retorna nome e dados básicos. Novo participante fica em pré-cadastro.
- Reservas avulsas disponíveis não exigem aprovação por padrão. O gestor pode exigir aprovação para todas ou apenas recorrentes.
- Participantes recebem status `pendente`, depois `pendente de pagamento` (laranja) e, após pagamento, `confirmado` (verde).
- O titular pode editar participantes; convidados apenas visualizam.
- O custo pode ser dividido igualmente ou pago integralmente pelo titular.
- A reserva só ocupa o horário após validação de disponibilidade; recorrências bloqueiam conflitos antes do envio.
- Check-in e checkout, quando habilitados na configuração do módulo, são feitos pelo operador e encerram a reserva.
