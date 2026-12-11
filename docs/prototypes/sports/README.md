# Protótipos — Campos e quadras esportivas

Abra os arquivos HTML diretamente no navegador. Todos usam o mesmo cabeçalho, cores e componentes do ServiceHub e possuem layout desktop, tablet, mobile e largura de dobráveis.

## Fluxo

1. `sports-service-management.html` — gestor configura e cria/edita/exclui campos.
2. `sports-module-settings.html` — dados da unidade, endereço, horários e regras de aprovação/divisão.
3. `sports-client-service.html` — página pública do parceiro, com carrossel, detalhes e reserva.
4. `sports-client-booking.html` — reserva do cliente em etapas, incluindo pagamento.
5. `sports-payment.html` — divisão do pagamento, status por participante e conclusão.
6. `sports-operator-reservations.html` — calendário por quadra, reservas do dia, solicitações e acesso único à nova reserva.
7. `sports-operator-booking.html` — reserva assistida do operador, com pagamento e conclusão.
8. `sports-live-monitor.html` — monitor operacional em tela cheia, separando partidas ativas das próximas.
9. `sports-reservation-details.html` — “Minhas reservas”, filtros e detalhes do cliente.
10. `sports-teams.html` — escala de times, posições e avaliações dentro da reserva.
11. `sports-skills.html` — perfil de habilidades e avaliações secretas.

Os botões de navegação entre protótipos são apenas demonstrativos. A implementação Flutter deve reaproveitar os contratos e endpoints existentes.
