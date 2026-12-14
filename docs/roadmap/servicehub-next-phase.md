# Roadmap ServiceHub — próxima fase

Este roadmap organiza as mudanças solicitadas sem alterar a arquitetura já
estável do estacionamento. Cada novo tipo de serviço continua sendo um módulo
próprio, com tabelas, permissões, reservas e relatórios específicos, enquanto
o parceiro administra tudo pela mesma conta.

## Ordem de execução

1. Estabilização visual e do fluxo de reservas do estacionamento.
2. Conveniência com categoria lanchonete, menu online e comandas.
3. Novo módulo de aluguel de campos de futebol.
4. Notificações, relatórios, auditoria e preparação para expansão.

## Fase 0 — correções imediatas

### Identidade visual

- Reposicionar o background animado do login para ocupar toda a área, com mapa
  escuro, rotas ciano/azul, pins, pontos e movimento suave.
- Usar o ícone ServiceHub vetorial como fonte principal.
- Gerar variantes oficiais: fundo transparente, fundo claro e modo escuro.
- Gerar os rasters necessários para launcher Android, iOS e web a partir do
  mesmo SVG, evitando que o aparelho continue usando o ícone antigo.
- Manter o card claro com logo `Service` azul e o painel escuro com `Service`
  branco.

### Reserva de estacionamento

- Ocultar “Agendar reserva” para planos por hora.
- Exibir agendamento somente para diária, semanal e mensal.
- Ao agendar uma data futura, exigir data e hora de chegada dentro da janela
  de funcionamento da unidade.
- “Confirmar reserva” não pede novamente data/hora; apenas reabre o resumo,
  envia para pagamento e confirma após aprovação.
- Pagamento aprovado deve bloquear a categoria/vaga pelo período contratado.
- Para uma chegada às 14:50, considerar a vaga indisponível a partir de
  14:20 (30 minutos de proteção operacional). O intervalo deve ser calculado
  no backend por categoria, unidade e reservas conflitantes.
- Exibir no mapa a capacidade restante considerando reservas confirmadas,
  ocupação e a janela de 30 minutos.

### Critérios de aceite da Fase 0

- Plano por hora não exibe agendamento nem solicita data futura.
- Plano diário/semanal/mensal exibe data/hora uma única vez.
- Duas reservas não conseguem ocupar a mesma categoria no mesmo intervalo.
- Ao confirmar pagamento, a disponibilidade muda sem reiniciar a tela.
- O login apresenta o mesmo background responsivo em web, Android e iOS.

## Fase 1 — Conveniência e lanchonete

### Gestão do parceiro

- Criar o tipo de conveniência `snack_bar`/lanchonete dentro da unidade,
  reutilizando o módulo de conveniência já existente.
- Configurar: menu ativo/inativo, categorias, subcategorias, produtos,
  adicionais, preços, estoque, disponibilidade e imagem.
- Configurar opcionalmente taxa de couvert e serviço de garçom (10% ou valor
  configurável), com ativação por unidade.
- Permitir gerar QR Code por unidade/mesa, abrindo um menu web público.

### Menu online

- URL pública somente para catálogo e criação de comanda; nenhum acesso ao
  painel interno.
- Mostrar unidade, logo, horário, categorias, produtos, adicionais,
  indisponibilidade e preço vigente.
- Aplicar idioma PT-BR/EN conforme preferência do cliente.

### PDV e comandas

- Operador com turno ativo pode criar comanda para:
  - cliente já cadastrado; ou
  - pré-cadastro com nome, CPF e telefone.
- Para cliente cadastrado, associar a comanda sem criar nova credencial.
- Para pré-cadastro, enviar convite com token de uso único e expiração. No
  primeiro acesso, exigir definição de senha; não armazenar senha temporária em
  texto puro.
- Comanda contém itens, adicionais, quantidade, observações, subtotal,
  couvert, serviço, descontos, total e status.
- PDV deve listar abas “Abertas” e “Pagas”, com busca por cliente/comanda.
- Pagamento gera comprovante operacional não fiscal e registra entrada no
  caixa de conveniência.
- Fechamento de turno consolida vendas, troco, pagamentos e diferenças.

### API sugerida

- `GET/PUT /partners/{partner_id}/convenience/menu`
- `GET/POST /partners/{partner_id}/convenience/categories`
- `GET/POST /partners/{partner_id}/convenience/products`
- `GET/POST /convenience/orders`
- `POST /convenience/orders/{id}/items`
- `POST /convenience/orders/{id}/pay`
- `GET /convenience/orders/{id}/receipt`
- `POST /convenience/invites/{id}/redeem`

## Fase 2 — Serviço de aluguel de campos

O aluguel de campos entra como novo `service_type`, equivalente a
estacionamento e locação veicular. Não deve reutilizar tabelas de vagas ou
veículos.

### Gestão do parceiro

- Cadastro de unidade, campos e modalidades: society, futebol 7, futsal etc.
- Cada campo possui nome, capacidade, dimensões, cobertura, iluminação,
  gramado/piso, fotos, regras e preço por faixa de horário.
- Configurar horário de funcionamento e intervalo mínimo entre reservas.
- Bloquear campo individualmente ou toda uma categoria.
- Criar promoções e preços diferenciados por dia da semana/horário.

### Cliente

- Buscar cidade/localização e filtrar por serviço “Campos”.
- Selecionar unidade, data, horário, duração e campo disponível.
- Visualizar preço total, regras, localização e política de cancelamento.
- Pagar e receber confirmação/notificação da reserva.

### Operador e gestor

- Tela “Operação dos campos” com calendário diário.
- Lista de reservas do dia separada por confirmadas, pendentes e concluídas.
- Clicar em horário livre para criar reserva operacional.
- Abrir detalhe de uma reserva, cancelar conforme permissão e registrar
  check-in/checkout manual.
- Alertar quando a reserva estiver próxima do fim e quando ultrapassar o
  horário contratado.
- Dashboard com ocupação, horas vendidas, receita, ticket médio, campos mais
  utilizados e cancelamentos.

### Modelo de dados sugerido

- `sports_field_units`
- `sports_fields`
- `sports_field_pricing`
- `sports_field_reservations`
- `sports_field_availability_blocks`
- `sports_field_checkins`
- `sports_field_reports`

As reservas devem guardar snapshot de preço, taxa, horário e regras aceitas.
O ciclo operacional reutiliza os estados comuns (`pre_reserved`, `confirmed`,
`checked_in`, `completed`, `cancelled`) sem criar regras específicas no widget.

## Regras compartilhadas

- Disponibilidade, preço, taxa e conflito são decididos pela API.
- Toda reserva registra unidade, tipo de serviço, usuário, ator da criação,
  data/hora, pagamento e termos aceitos.
- Operadores só veem a unidade/serviço do turno ativo; gestores veem as
  unidades autorizadas.
- Mensagens de erro e sucesso passam pela central de resposta da API.
- Ações duplicadas devem ser protegidas por idempotência no backend e estado
  de carregamento no Flutter.
- Datas são armazenadas em UTC e exibidas no fuso da unidade/usuário.
- Cobranças de taxa e split permanecem independentes do módulo; cada reserva
  guarda o snapshot das taxas aplicadas.

## Testes manuais obrigatórios

1. Reserva de estacionamento por hora: check-in, pagamento no checkout e
   checkout.
2. Reserva de estacionamento agendada: pagamento antecipado, janela de 30
   minutos e conflito de capacidade.
3. Comanda de lanchonete para cliente cadastrado e pré-cadastrado.
4. Pagamento de comanda com couvert/serviço ativado e desativado.
5. Fechamento separado do caixa de estacionamento e conveniência.
6. Reserva de campo em horário livre, conflito, cancelamento e encerramento.
7. Operador sem permissão tentando editar produto, campo ou preço.
8. Validação em web, Android e iOS nos tamanhos mobile, tablet e desktop.

## MVP x V2

### MVP desta rodada

- Correções de reserva e branding.
- Menu/PDV/comandas de lanchonete.
- Cadastro, disponibilidade, reserva, pagamento e calendário de campos.
- Check-in/checkout manuais e notificações básicas.

### V2

- Leitura de QR Code na mesa integrada a atendimento em tempo real.
- Chat cliente–parceiro.
- Integração de maquininhas Android.
- Ativação de contas com tokens persistidos de forma revogável, auditoria de
  uso e limite de tentativas/reenvios por e-mail ou WhatsApp.
- Reconhecimento de placa/face e automações de portaria.
- Cobranças automáticas de multas e integrações externas.

## Dependências e riscos

- Definir granularidade mínima dos horários dos campos (30 ou 60 minutos).
- Definir política de cancelamento e reembolso específica dos campos.
- Confirmar se o menu online permite pedido sem login ou exige telefone.
- Validar textos de termos e privacidade com advogado brasileiro antes da
  publicação.
- Gerar os ícones raster a partir do SVG antes de publicar nas lojas.
