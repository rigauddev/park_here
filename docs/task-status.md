# ServiceHub — inventário de tarefas e continuidade

Última revisão: 07/12/2026. Percentuais são estimativas de escopo do MVP,
não métricas de produção. Uma tarefa só é **concluída** quando possui fluxo
implementado, contrato atualizado (quando necessário) e validação registrada.

## Regra visual obrigatória

HTML, imagens e mockups aprovados são referências, nunca telas executáveis. Cada
protótipo deve ser recriado em Flutter responsivo, com rota, estado e endpoints
ligados. A existência do arquivo HTML não conta como implementação.

## Concluídas ou estabilizadas

| Bloco | Status | Progresso |
| --- | --- | ---: |
| Taxas canônicas de reserva (1% cliente / 3% parceiro) | concluída | 100% |
| Overrides de taxa por parceiro/unidade | concluída | 100% |
| Separação de taxa por reserva e mensalidade de funcionalidade | concluída | 100% |
| Cadastro e gestão básica de parceiros/unidades | concluída | 100% |
| Visibilidade pública do parceiro no mapa | concluída | 100% |
| Fluxo base de reservas de estacionamento | concluída | 90% |
| Sementes demo/homologação e contas de teste | concluída | 90% |

## Em andamento

| Bloco | Próximo resultado | Progresso |
| --- | --- | ---: |
| Locação de veículos | operação completa de retirada/devolução, contrato e conciliação | 75% |
| Turismo/agência | reservas operacionais, passageiros, passeios, frota e relatórios | 70% |
| Financeiro do parceiro e da plataforma | entradas, recebíveis, repasses e filtros por unidade | 65% |
| Afiliados e guias | páginas públicas, vínculos aprovados e atribuição por URL | 65% |
| Conveniência/PDV/estoque | comandas, estoque, código unitário/caixa e fechamento | 55% |
| Campos e quadras | configuração, reservas responsivas, participantes, pagamento, escalação e avaliações | 75% |
| Identidade visual/login responsivo | aplicação consistente web, tablet, Android e iOS | 60% |

## Backlog priorizado

## Correções prioritárias em andamento (07/12/2026)

- [x] Corrigir `CustomerSignup`: remover import local de `HTTPException` que
  causa `UnboundLocalError` quando telefone ou e-mail já existem.
- [x] Aplicar migration `ae5f6a7b8c9d_partner_map_visibility` em homologação;
  sem ela o cadastro de parceiro falha com `Unknown column
  partner_profiles.is_map_visible`. Validar com `alembic current` e
  `alembic upgrade head` dentro do container da API.
- [x] Adicionar prévia editável da foto de perfil no cadastro de cliente
  (seleção local, troca e persistência local para o primeiro acesso).
- [ ] Validar cadastro de cliente e parceiro ponta a ponta após a migration,
  incluindo e-mail/telefone duplicados e rollback sem registros órfãos.
- [x] Permitir e-mails sintaticamente válidos em domínios reservados
  (`.test`, `.local`, `.invalid`) para homologação local, mantendo validação
  normal para domínios reais.
- [x] Cadastro de cliente não autentica automaticamente; após concluir,
  retorna à tela de login.
- [x] Isolar unidades no endpoint de gestão: um parceiro de turismo não recebe
  unidades legadas de estacionamento; o contador de serviços turísticos usa
  as ofertas ativas da unidade.
- [ ] Avaliações do parceiro: carrossel com foto/comentário, página de todos
  os comentários e seleção dos destaques pelo gestor.
- [ ] Padronizar configuração de check-in/checkout por módulo (somente
  check-in ou ambos; geolocalização, mídia até cinco fotos e checklist
  reutilizável no checkout).

O backlog de novos módulos permanece pausado até estes itens passarem nos
testes de homologação.

1. **Pagamento Mercado Pago**: Pix/cartão, webhook, split, reembolso e
   conciliação idempotente.
2. **Modo associado**: planos recorrentes por parceiro; tela do gestor para
   associados, cobranças e status; tela do cliente “Minhas associações” com
   planos ativos/inativos e benefícios. Aplicável inicialmente a quadras,
   clubes e outros parceiros que ativarem planos recorrentes.
3. **Hotel/pousada com restaurante**: restaurante opcional, menu online,
   pedidos offline-first, estoque, comanda do hóspede e taxa por pedido.
4. **Lava-jato**: catálogo por tipo de veículo, agenda e operação completa.
5. **Catálogo de vendas**: lojas de eletrônicos e outros parceiros de venda,
   usando a reserva/venda genérica e taxa administrativa padrão de 1%, com
   override individual por parceiro. Esse módulo só entra após o fluxo de
   turismo, locação e quadras estar estável.
6. **Relatórios avançados**: repasses agendados em até cinco dias úteis,
   folha, comissões, auditoria e exportação.
7. **Notificações**: FCM/APNs, e-mail e lembretes de reserva.
8. **Observabilidade**: métricas, rastreamento de erros da API, alertas e
   auditoria multi-tenant.
9. **Automação V2**: leitura de placa, reconhecimento facial, portaria e
   integração de câmeras, sempre com consentimento e fallback manual.

## Pausadas ou dependentes de decisão

- Integração real de pagamentos: depende de credenciais e homologação do
  Mercado Pago.
- E-mails/MFA: dependem de domínio verificado e configuração do provedor.
- Publicação definitiva nas lojas: depende de identidade, URLs e políticas
  finais.

## Checklist por módulo

### Estacionamento

- [x] mapa, busca, disponibilidade, reserva e serviços extras;
- [x] operação manual de check-in/checkout;
- [x] taxas globais e snapshot de preço;
- [ ] operação offline e sincronização idempotente;
- [ ] pagamento real, split, reembolso e impressão.

### Locação de veículos

- [x] frota, categorias, acessórios, proteções e termos;
- [x] reserva assistida por etapas e contrato;
- [x] check-in com fotos e checkout operacional;
- [ ] revisar vistoria offline, multas e manutenção vinculadas;
- [ ] impressão assinada e conciliação de saldo.

### Turismo/agência e guia

- [x] passeios, calendário, passageiros e dados de transporte;
- [x] comissões de operador/afiliado e gestão básica;
- [ ] separar definitivamente saídas/embarcações na reserva;
- [ ] cartão de embarque, QR individual, operação offline e relatórios;
- [ ] completar páginas públicas de guia e afiliado.

### Campos e quadras

- [x] cadastro de campos, horários e disponibilidade;
- [x] reserva por data/faixa de horário;
- [ ] configuração completa de preços, bloqueios e recorrência;
- [ ] associados, planos mensais e rateio de reserva em grupo;
- [ ] operação offline e impressão.

### Conveniência, PDV e estoque

- [x] catálogo, produtos, comandas e vendas básicas;
- [ ] estoque offline e sincronização de conflitos;
- [ ] código de barras de unidade e caixa, lote, validade e estoque mínimo;
- [ ] integração com impressora e fila de pedidos offline;
- [ ] preparação fiscal (NCM/CEST/CFOP) e emissão somente após homologação.

### Financeiro, RH e administração

- [x] taxas, contas básicas, comissões e folha inicial;
- [ ] contas recorrentes, repasses agendados e conciliação;
- [ ] relatório por parceiro/unidade/módulo com 1% e 3% separados;
- [ ] auditoria, exportação, observabilidade e alertas;
- [ ] ativação/desativação de parceiros, usuários e funcionalidades em todas as telas.

## Critérios para retomar uma tarefa

O responsável deve primeiro anexar o fluxo, a tela (web/mobile quando houver),
permissões, payloads, cenários de erro e impacto no seed. O trabalho só passa a
“em andamento” depois dessa revisão; ao pausar, registrar o motivo e o próximo
passo concreto.

## Sobre a prévia visual no Pages

O link do Pages é uma página privada do ambiente do ChatGPT, não uma rota do
ServiceHub nem um arquivo publicado na AWS. “Unavailable Page” significa que a
página não está acessível na conta/ambiente atual; não significa que a tela foi
implementada no Flutter. A referência local replicável está em
[`docs/prototypes/service-landing-standard.html`](prototypes/service-landing-standard.html)
e as especificações visuais ficam em `docs/design/` e
`docs/servicehub-screen-flow-inventory.md`. Toda futura tela deve apontar para
uma referência local e para a rota real antes de ser marcada como concluída.
