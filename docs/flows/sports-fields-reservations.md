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
  G --> T[Buscar CPF: cliente existente ou pré-cadastro]
  T --> U[Notificação de convite e pagamento individual]
  M --> V[Escalação 2D: times, posições e reservas]
  V --> N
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
- A busca de participante é exclusivamente por usuários `customer`, nunca por
  gestores ou operadores. CPF duplicado na mesma reserva é rejeitado.
- Um participante novo recebe pré-cadastro com senha de primeiro acesso; quando
  houver e-mail, a ativação é enviada pelo serviço de onboarding. A notificação
  push fica registrada como pendente até o adaptador FCM ser habilitado.
- A escalação 2D é persistida por participante (time, posição, função e reserva)
  e pode ser exibida dentro dos detalhes da reserva; a visualização 3D fica como
  evolução visual, sem bloquear o fluxo do MVP.

## Implementação Flutter

Os protótipos em `docs/prototypes/sports/` são referências visuais. As telas
usadas pelo aplicativo são widgets Flutter responsivos e estão conectadas ao
menu de gestão de serviços:

| Fluxo | Widget Flutter | Acesso |
| --- | --- | --- |
| Reservas do parceiro | `sports_partner_reservations_page.dart` | Minhas empresas → Reservas |
| Detalhes e participantes | `sports_reservation_details_page.dart` | Ver detalhes em uma reserva |
| Pagamento | `sports_payment_page.dart` | Detalhes → Registrar pagamento |
| Times e posições | `sports_teams_page.dart` | Detalhes → Ver escalação |
| Avaliações | `sports_evaluation_page.dart` | Detalhes → Avaliar participantes (após conclusão) |
| Operação ao vivo | `sports_field_operations_page.dart` | Minhas empresas → Operações |
| Gestão de campos/configurações | `sports_field_service_management_page.dart` | Minhas empresas → Gestão do serviço |

Os endpoints de participantes, equipes, habilidades e pagamento usam os
contratos `/sports/reservations/{id}/participants`, `/teams`, `/skills` e
`/pay`, respectivamente. O monitoramento ao vivo continua dentro da tela de
operações; o protótipo HTML de calendário operacional foi descartado para não
duplicar o fluxo.
