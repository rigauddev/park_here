# Configuração comercial — locação veicular

## Objetivo

Centralizar o que é comercialmente configurável pela locadora sem deslocar a
fonte de verdade financeira para o aplicativo. Preço, disponibilidade, taxas e
cancelamento são sempre calculados e congelados no backend no momento da
reserva.

## Fluxo do parceiro

1. O parceiro cria a conta, informa os dados empresariais e escolhe
   **Locação veicular** como primeiro serviço ou como nova unidade.
2. Após a aprovação, o primeiro acesso conduz à configuração da unidade:
   endereço/geolocalização, horário de atendimento, logo, aceite de afiliados,
   documentos, termos e regras comerciais.
3. Em seguida o parceiro cria grupos, frota, planos, proteções e acessórios.
4. A unidade só é publicada quando os campos obrigatórios do serviço estiverem
   completos. O cadastro pendente permanece privado e mostra o estado de
   análise; a conta não tem acesso operacional até a aprovação.

## Taxa de reserva

Cada plano pode escolher exatamente um modo:

| Modo | Configuração | Cálculo |
| --- | --- | --- |
| Percentual | `reservation_fee_value` de 0 a 100 | percentual aplicado ao total final da reserva |
| Fixo | `reservation_fee_value` em reais | valor único, limitado ao total final |

O valor calculado, o plano e as taxas da plataforma são gravados na reserva.
Uma edição posterior do plano nunca reprecifica reservas existentes.

## Cancelamento e reembolso

O parceiro poderá escolher uma política comercial predefinida e escrever os
termos complementares. A implementação deve manter estes princípios:

- exibir, antes do aceite, preço total, taxa de reserva, seguro/proteção,
  disponibilidade e condições de cancelamento;
- permitir o cancelamento pelo mesmo canal de contratação e confirmar o
  recebimento do pedido;
- registrar data, regra aplicada e memória de cálculo do reembolso/crédito;
- separar o valor da taxa administrativa global da política da locadora;
- não reter automaticamente valores em caso que exija reembolso legal.

O CDC estabelece direito de arrependimento de sete dias para contratações fora
do estabelecimento e devolução imediata dos valores nesse contexto. O Decreto
7.962/2013 exige resumo contratual, correção de erros antes da conclusão,
confirmação e mecanismo de cancelamento no comércio eletrônico. Portanto,
qualquer política de retenção após esse período precisa de validação jurídica
antes de ser ativada em produção, especialmente para reservas próximas da data
de retirada.

Referências oficiais para a revisão jurídica da política:

- [Código de Defesa do Consumidor — Lei nº 8.078/1990, art. 49](https://www.planalto.gov.br/ccivil_03/leis/l8078compilado.htm)
- [Decreto nº 7.962/2013 — comércio eletrônico](https://www.planalto.gov.br/ccivil_03/_ato2011-2014/2013/decreto/d7962.htm)

No MVP, as opções propostas são somente regras parametrizadas e auditáveis:

- cancelamento com reembolso integral dentro da janela aplicável;
- fora da janela, crédito futuro ou reembolso parcial conforme política
  publicada;
- taxa administrativa global, quando aplicável, demonstrada separadamente;
- revisão manual para conflitos, chargeback, fraude ou exceção legal.

## Critérios de aceite técnico

- API aceita somente `percentage` ou `fixed` para a taxa de reserva.
- Valor fixo não excede o total da reserva; percentual é calculado no servidor.
- Cliente vê uma única composição de valores antes de criar a intenção de
  pagamento.
- Uma intenção de pagamento não confirma a reserva; a confirmação depende do
  provedor autenticado/webhook.
- Parceiro vê reservas, cancelamentos e repasses por unidade; a gestão do app
  vê taxa de plataforma separada.
- Documento/termo enviado pelo parceiro tem acesso autenticado e escopado ao
  tenant; não há URL pública permanente para anexos.

## Próximas tarefas

1. Criar a tela de regras de cancelamento e armazenamento de uma versão de
   política na reserva.
2. Implementar upload seguro e visualização autenticada do PDF de termos.
3. Transformar o cadastro pós-aprovação em checklist/wizard por tipo de
   serviço, reaproveitando os campos comuns de unidade.
4. Integrar Mercado Pago: intenção, webhook autenticado, conciliação,
   idempotência e estorno. Nenhuma confirmação pode vir do Flutter.
