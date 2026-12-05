# ServiceHub — inventário de tarefas e continuidade

Última revisão: 05/12/2026. Percentuais são estimativas de escopo do MVP,
não métricas de produção. Uma tarefa só é **concluída** quando possui fluxo
implementado, contrato atualizado (quando necessário) e validação registrada.

## Concluídas ou estabilizadas

| Bloco | Status | Progresso |
| --- | --- | ---: |
| Taxas canônicas de reserva (1% cliente / 3% parceiro) | concluída | 100% |
| Overrides de taxa por parceiro/unidade | concluída | 100% |
| Separação de taxa por reserva e mensalidade de funcionalidade | concluída | 100% |
| Cadastro e gestão básica de parceiros/unidades | concluída | 100% |
| Visibilidade pública do parceiro no mapa | concluída | 100% |
| Fluxo base de reservas de estacionamento | concluída | 90% |
| Sementes demo/homologação e contas de teste | concluída | 85% |

## Em andamento

| Bloco | Próximo resultado | Progresso |
| --- | --- | ---: |
| Locação de veículos | operação completa de retirada/devolução, contrato e conciliação | 75% |
| Turismo/agência | reservas operacionais, passageiros, passeios, frota e relatórios | 70% |
| Financeiro do parceiro e da plataforma | entradas, recebíveis, repasses e filtros por unidade | 65% |
| Afiliados e guias | páginas públicas, vínculos aprovados e atribuição por URL | 65% |
| Conveniência/PDV/estoque | comandas, estoque, código unitário/caixa e fechamento | 55% |
| Campos e quadras | configuração, calendário, associados e reservas | 50% |
| Identidade visual/login responsivo | aplicação consistente web, tablet, Android e iOS | 60% |

## Backlog priorizado

1. **Pagamento Mercado Pago**: Pix/cartão, webhook, split, reembolso e
   conciliação idempotente.
2. **Modo associado**: planos recorrentes por parceiro; tela do gestor para
   associados, cobranças e status; tela do cliente “Minhas associações” com
   planos ativos/inativos e benefícios. Aplicável inicialmente a quadras,
   clubes e outros parceiros que ativarem planos recorrentes.
3. **Hotel/pousada com restaurante**: restaurante opcional, menu online,
   pedidos offline-first, estoque, comanda do hóspede e taxa por pedido.
4. **Lava-jato**: catálogo por tipo de veículo, agenda e operação completa.
5. **Relatórios avançados**: repasses agendados em até cinco dias úteis,
   folha, comissões, auditoria e exportação.
6. **Notificações**: FCM/APNs, e-mail e lembretes de reserva.
7. **Observabilidade**: métricas, rastreamento de erros da API, alertas e
   auditoria multi-tenant.
8. **Automação V2**: leitura de placa, reconhecimento facial, portaria e
   integração de câmeras, sempre com consentimento e fallback manual.

## Pausadas ou dependentes de decisão

- Integração real de pagamentos: depende de credenciais e homologação do
  Mercado Pago.
- E-mails/MFA: dependem de domínio verificado e configuração do provedor.
- Publicação definitiva nas lojas: depende de identidade, URLs e políticas
  finais.

## Critérios para retomar uma tarefa

O responsável deve primeiro anexar o fluxo, a tela (web/mobile quando houver),
permissões, payloads, cenários de erro e impacto no seed. O trabalho só passa a
“em andamento” depois dessa revisão; ao pausar, registrar o motivo e o próximo
passo concreto.
