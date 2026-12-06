# Índice de regras de negócio e roadmap consolidado

Revisão: 05/12/2026. Este documento é o índice de entrada para novas tarefas.
Os detalhes técnicos permanecem nos fluxos vinculados em `docs/flows/`.

## Visão do produto — central de serviços

O ServiceHub é uma central única para organizar serviços e atendimentos do
cliente e a operação do parceiro. O cliente consulta serviços próximos,
reserva, acompanha histórico e documentos e, quando aplicável, mantém
associações recorrentes. O parceiro configura sua unidade, agenda, equipe,
reservas, financeiro e operação em um único espaço. Clínicas, barbearias,
salões, oficinas e academias são extensões futuras do mesmo núcleo, com dados
específicos isolados por módulo. Contratos, projetos e registros de atendimento
devem ser vinculados à reserva/serviço e nunca misturados entre parceiros.

Regra arquitetural: tudo que é genérico (identidade, unidade, localização,
horário, disponibilidade, reservas, taxas, permissões, auditoria, financeiro,
notificações e documentos) usa o mesmo contrato; somente a etapa específica do
módulo é substituída. Esta regra prepara a futura extração para microsserviços
sem duplicar telas ou regras.

## Legenda de status

- **Concluído**: implementado e validado no código/contrato.
- **Iniciado**: existe código ou tela, mas falta fechar o fluxo ponta a ponta.
- **Refinado**: requisitos e decisões registrados, ainda sem implementação completa.
- **Pausado**: depende de fornecedor, decisão comercial ou validação externa.
- **Backlog**: ainda não iniciado.

## Regras comuns a todos os módulos de reserva

1. Parceiro possui uma ou mais unidades/módulos; o primeiro é matriz e os seguintes são filiais.
2. Cada módulo tem configuração comum (dados, endereço, geolocalização, horário, taxas, equipe e publicação) e configuração específica do serviço.
3. O backend é a fonte de verdade para disponibilidade, preço, status e unidade.
4. Fluxo padrão: disponibilidade → cliente/passageiros → dados específicos → resumo → registro/pagamento → confirmação → operação/check-in → checkout.
5. Operador pode criar e operar reservas; gestor configura políticas, equipe, tarifas e relatórios.
6. Toda reserva tem uma cobrança administrativa de 1% para o cliente e 3% para o parceiro, sobre o valor total, lançada uma vez no primeiro pagamento.
7. Mensalidades de funcionalidades contratadas são independentes da reserva.
8. Pré-reserva não garante disponibilidade até atingir a condição de pagamento ou confirmação definida pelo parceiro.
9. Todo snapshot de preço, taxa, comissão e termos é preservado na reserva.
10. Dados de cartão, CVV e biometria não são armazenados; automações de placa/face são V2, com fallback manual.

## Inventário por módulo

| Módulo | Status | Implementado/refinado | Próximas tarefas |
| --- | --- | --- | --- |
| Estacionamento | Iniciado (90%) | mapa, disponibilidade, reservas, serviços extras, check-in/out manual, taxas | offline, pagamento real, impressora, relatórios finais |
| Locação de veículos | Iniciado (75%) | frota, configuração, reserva assistida, contrato, proteção, check-in/out | offline, vistoria completa, saldo/pagamento único, multas, impressão |
| Turismo/agência | Iniciado (70%) | passeios, calendário, passageiros, embarcações, operação e comissões | reservas por saída/transporte, cartão de embarque, offline, relatórios |
| Campos e quadras | Iniciado (50%) | campos, calendário, horários e reservas básicas | configuração completa, associados, recorrência, operação offline |
| Conveniência/PDV | Iniciado (55%) | produtos, comandas, PDV e estoque inicial | offline, sincronização, códigos caixa/unidade, impressora e fiscal |
| Afiliado | Iniciado (65%) | vínculos aprovados, marketplace, links e página pública | atribuição robusta, carteira, repasses e relatórios |
| Guia turístico | Iniciado (65%) | perfil, passeios próprios e indicações | agenda completa, comissão, página pública e operação |
| Lava-jato | Refinado (20%) | conceito e categoria de mobilidade | catálogo, agenda, preços e operação |
| Hotel/pousada | Backlog (0%) | regras iniciais no roadmap | hospedagem, restaurante opcional, menu e pedidos offline |

## Funcionalidades transversais

| Funcionalidade | Status | Próxima entrega |
| --- | --- | --- |
| Taxas 1%/3% por reserva | Concluído | validar manualmente em todos os módulos |
| Planos mensais de funcionalidades | Iniciado | cobrança, vigência, renovação e conciliação |
| Financeiro parceiro/plataforma | Iniciado (65%) | ledger por unidade, contas a pagar/receber, repasses e exportação |
| RH, escala e folha | Iniciado | folha automática por salário/comissão e permissões |
| Dashboard por módulo | Iniciado | indicadores específicos e filtros por unidade |
| Associados e planos recorrentes | Refinado | quadras primeiro; gestor e “Minhas associações” |
| Notificações e e-mail | Pausado | domínio, SES/FCM e templates homologados |
| Observabilidade | Backlog | logs estruturados, métricas, alertas e auditoria |
| Internacionalização | Iniciado | remover textos mistos e respeitar idioma escolhido |

## Offline-first e operação sem internet

### Ordem de implementação

1. Fila local de comandos com `idempotency_key`, usuário, unidade, horário, payload mínimo e assinatura local.
2. Cache local de agenda, frota, produtos, reservas e regras de preço com validade e versão.
3. Offline somente para criar reserva operacional, check-in, checkout, venda PDV, impressão e atualização de estoque.
4. Exibir “pendente de sincronização”; não confirmar pagamento online nem repasse sem confirmação do servidor.
5. Sincronizar ao recuperar rede em ordem causal, com deduplicação e resolução de conflito pelo servidor.
6. Registrar auditoria local e no backend após sincronização.

### Critérios de aceite

- operador atende reserva e faz check-in sem conexão;
- PDV continua vendendo e imprimindo comprovante operacional;
- duas sincronizações não duplicam reserva, venda ou estoque;
- conflitos aparecem para o gestor sem apagar dados;
- pagamento e split só mudam para confirmado após confirmação do provedor.

## Impressão e fiscal

A Epson TM-T20X suporta USB/serial e ESC/POS; o guia técnico oficial também indica APD, OPOS e Epson ePOS SDK. A versão Ethernet é um modelo separado. Referências oficiais: [produto Epson Brasil](https://epson.com.br/Para-empresas/Impressoras/Impressoras-de-Pontos-de-Venda/Impressora-de-Recibos-Epson-TM-T20X-%28Serial-USB%29/p/C31CH26031), [guia técnico](https://download4.epson.biz/sec_pubs/bs/pdf/TM-T20X_trg_en_revD.pdf) e [comandos ESC/POS](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/tmt20x.html).

### Plano

1. MVP: agente local no computador do operador recebe recibo assinado do backend e imprime via ESC/POS; navegador/mobile não acessam USB diretamente.
2. Implementar texto, QR Code, corte, status e reimpressão idempotente.
3. Separar cupom operacional não fiscal de documento fiscal; decidir NFC-e, SAT ou NF-e e requisitos tributários antes de ativar emissão.
4. Testar primeiro a TM-T20X disponível, depois Ethernet e outras impressoras.
5. Preparar NCM/CEST/CFOP/unidade/origem nos produtos, sem emissão fiscal antes da homologação tributária.

## Ordem recomendada

1. Testes manuais atuais e correções de regressões de reservas/taxas.
2. Contrato padrão de reserva e operação offline.
3. Offline para estacionamento, locação, turismo e PDV.
4. Agente de impressão e recibo operacional na Epson.
5. Financeiro, repasses, folha e relatórios por unidade.
6. Mercado Pago, split e conciliação.
7. Associados para quadras/campos.
8. Hotel/pousada com restaurante.

## Decisões pendentes antes de codificar

- Offline pode confirmar reserva sem pagamento ou somente registrar pendência?
- Qual computador ficará ligado à TM-T20X e qual conexão será usada?
- O primeiro documento fiscal será NFC-e, SAT ou apenas cupom não fiscal?
- Associados pagarão diretamente ao parceiro ou por split do ServiceHub?
- Qual política de expiração de dados offline e documentos será adotada?
