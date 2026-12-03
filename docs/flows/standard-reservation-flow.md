# Fluxo padrão de reservas por módulo

Este é o contrato comum para qualquer serviço publicado no ServiceHub. Cada
módulo pode inserir uma etapa específica, mas não deve criar um segundo fluxo
de reserva ou uma tela paralela sem reutilizar estas etapas.

## Etapas

1. **Período e disponibilidade** — o cliente ou operador informa data/horário
   (quando aplicável) e a API retorna somente ofertas, veículos, campos ou
   saídas disponíveis.
2. **Cliente e participantes** — pesquisar primeiro por CPF. Se não existir,
   abrir o pré-cadastro compartilhado (nome, CPF, e-mail ou telefone e demais
   campos específicos). Em grupo, cada participante recebe seu próprio
   registro, mas pode compartilhar o mesmo número de reserva.
3. **Oferta do módulo** — selecionar o recurso específico. Exemplos: veículo
   e proteção na locação; passeio, saída/embarcação e passageiros no turismo;
   campo e horário nos esportes.
4. **Resumo e regras** — mostrar período, preço, taxas, comissão aplicável,
   política de cancelamento e termos antes de confirmar.
5. **Pagamento/forma de pagamento** — no MVP registra método, status, valor
   pago e valor pendente. A integração com o provedor pode substituir esta
   etapa sem mudar as telas anteriores.
6. **Confirmação** — pagamento de taxa ou total torna a reserva confirmada;
   sem pagamento ela permanece pré-reserva. Operador autorizado pode registrar
   uma reserva sem fila de aceite, conforme a política da unidade.
7. **Execução do serviço** — check-in, entrega, embarque ou início do horário,
   usando a etapa específica do módulo.
8. **Conclusão** — checkout/encerramento, ocorrências, avaliação e lançamento
   financeiro.

## Central de reservas

A lista deve ser única por usuário/unidade e paginada. Ela aceita filtros por
serviço, parceiro/unidade, data, status operacional e status de pagamento.
Para turismo, a visualização operacional agrupa por passeio e saída (por
exemplo, embarcação), exibindo capacidade, participantes e pagamento de cada
passageiro.

## Alertas

Reservas confirmadas com data futura devem gerar um lembrete 24 horas antes.
O MVP pode registrar o evento em uma fila/tabela de notificações e exibi-lo no
app; envio por e-mail/push é um adaptador posterior. O evento deve ser
idempotente por reserva e tipo (`reservation_reminder_24h`).

## Critérios de aceite

- Nenhum módulo apresenta uma tela de reserva que ignore disponibilidade.
- Operador autorizado não recebe uma etapa de aceite do próprio parceiro.
- A reserva só bloqueia capacidade quando a regra de pagamento da unidade for
  satisfeita.
- O total e as taxas são calculados pela API, nunca somente pelo Flutter.
- Após criar ou alterar uma reserva, a lista e os totais são invalidados e
  recarregados automaticamente.
