# Funcionalidades

## Motorista

- Escolher idioma na pagina inicial: Portugues Brasil ou Ingles.
- Entrar como cliente.
- Criar conta e autenticar.
- Formularios devem validar campos obrigatorios, e-mail, telefone, CPF/CNPJ, data, hora e senha forte antes de enviar para API.
- Visualizar estacionamentos no mapa.
- Buscar estacionamentos por cidade e, quando houver permissao, priorizar os mais proximos da geolocalizacao atual.
- Filtrar por vagas, cobertura, vagas VIP e servicos.
- Ver preco por hora, diaria e mensal.
- Fazer pre-reserva enquanto se desloca ate o estacionamento, com previsao de tempo de trajeto e hora estimada de chegada.
- Agendar reserva futura conforme horario de funcionamento e politica de cancelamento do estacionamento.
- Escolher plano e servicos adicionais.
- Pagar reserva.
- Fazer check-in ao chegar.
- Fazer checkout e receber valor final.
- Reportar incidente em uma reserva.
- Consultar a Central de Ajuda, com busca por perguntas sobre reservas,
  pagamentos, check-in/checkout e operação; conteúdos disponíveis em português
  e inglês.

## Estacionamento

- Entrar como parceiro.
- Cadastrar estacionamento como tenant.
- Enviar documentacao do estabelecimento, alvara e documentos pessoais do responsavel.
- Aguardar vistoria/aprovacao antes de publicar.
- Gerenciar usuarios internos: admin, operador, guia/servico.
- Parceiro guia turístico mantém empresa e tenant próprios, publica serviços de guia e pode solicitar afiliação a outros parceiros para indicar os serviços deles.
- Parceiros podem aceitar ou desativar afiliados por unidade/serviço. A oferta de comissão fixa ou percentual é definida para cada modalidade do serviço, mostrada ao guia antes da solicitação e congelada na reserva indicada.
- A indicação do guia é opcional na escolha do plano da reserva e independente da contratação de passeio/serviço de guia. A comissão do estacionamento é apurada pelo backend após a conclusão da reserva.
- Definir permissoes do operador ao criar usuario interno.
- Configurar precificacao.
- Configurar servicos adicionais.
- Cadastrar taxas repassadas pela plataforma por tipo de servico.
- Controlar vagas disponiveis.
- Cadastrar produtos de conveniência por unidade, com categoria,
  subcategoria, descrição e preço. Esses produtos são separados dos serviços
  extras contratados na reserva.
  O módulo é um add-on pago (`convenience_management`) e fica bloqueado até a
  contratação/liberação pela gestão do app; somente gestores podem alterar os
  produtos.
- O catálogo mantém categorias e subcategorias reutilizáveis por tenant. Cada
  produto pode ter código de barras, que o operador pesquisa no caixa; o caixa
  registra venda, forma de pagamento, valor recebido e troco.
- Validar check-in e checkout manualmente na portaria.
- Consultar reservas ativas, expiradas, canceladas e finalizadas.
- Ver no mapa operacional a previsao de chegada das pre-reservas recebidas.
- Consultar reservas agendadas e aplicar politica de cancelamento configurada.
- Usar caixa e dashboard operacional básico incluídos no serviço. O Financeiro
  Pro é um complemento administrativo separado que mostra relatórios reais de
  reservas, recebimentos e taxas por período; sua cobrança automática ainda
  depende da integração de pagamentos.

## Admin Plataforma

- Consultar tenants.
- Gerenciar planos.
- Gerenciar tipos de parceiro e categorias de servico.
- Cadastrar taxas por servico, categoria e parceiro.
- Aprovar ou reprovar documentacao.
- Registrar vistoria do estabelecimento.
- Acompanhar metricas de reservas, ocupacao e receita.
- Auditar incidentes e pagamentos.

## Servicos Adicionais

## Serviços turísticos

Serviços turísticos são um módulo próprio de parceiro (não devem ser
confundidos com o perfil de guia/afiliado). O parceiro publica passeios com
fotos, descrição, capacidade diária, preço opcional e questionário. O cliente
seleciona a data e quantidade de pessoas; o sistema verifica a capacidade,
cria uma pré-reserva e oferece o contato do parceiro via WhatsApp. O operador
confirma o valor (total ou parcial), e somente então o cliente paga pela área
de reservas. As taxas de reserva da plataforma seguem a mesma configuração
global/individual dos demais serviços.

Na conta do parceiro, o primeiro serviço cadastrado é a matriz e os seguintes
são filiais, mesmo quando utilizam módulos diferentes. O botão “Adicionar
serviço” sempre solicita o módulo antes de abrir o formulário específico.

O cadastro de uma nova unidade usa o mesmo assistente para todos os módulos:
dados comuns do parceiro, endereço, horário de funcionamento e, em seguida,
configurações específicas (frota, campos, passeios ou vagas). Assim, “Novo
serviço” nunca cria automaticamente outra locadora ou outro estacionamento.

## Locação de veículos (módulo ServiceHub)

O módulo de locação é uma categoria de parceiro independente da operação de
estacionamento. Uma empresa aprovada cadastra unidades e veículos com tarifa
diária; o cliente escolhe o período, recebe o total calculado pelo backend,
confirma a reserva e realiza check-in/checkout com quilometragem, fotos, itens e
ocorrências. A locação usa os mesmos princípios de autenticação, aprovação,
termos, pagamentos e auditoria, mas mantém suas tabelas próprias para não
misturar veículos alugáveis com veículos dos clientes ou vagas.

Cada reserva de locação calcula duas taxas da plataforma: `vehicle_rental_customer`,
acrescida ao total pago pelo cliente, e `vehicle_rental_partner`, descontada do
repasse ao parceiro. As duas são configuráveis globalmente e podem receber
override por parceiro, com snapshot persistido na reserva.

Status do MVP: `pending` (reserva criada aguardando pagamento/validação),
`confirmed` (pagamento integral ou taxa aprovada e agendamento confirmado),
`checked_in`, `completed` e `cancelled`. Veículos passam por
`available` → `reserved` → `available`. A integração Mercado Pago permanece
pausada neste bloco; a reserva deve ser ligada ao fluxo de pagamento existente
quando o Checkout Transparente for retomado.

Uma empresa pode contratar estacionamento, locação veicular e guia turístico na
mesma conta. O gestor alterna entre módulos pelo painel e pode marcar uma
unidade como matriz ou filial. A locadora possui tabelas, menu, permissões,
veículos, reservas e filtros próprios; ela não depende de uma vaga ou de uma
reserva de estacionamento. `parent_unit_id`/`parent_service_type` registram uma
relação organizacional opcional com qualquer serviço, e `parent_parking_id`
permanece como compatibilidade para a matriz de estacionamento legada.

Na gestão da locadora, veículos pertencem a grupos comerciais reutilizáveis
(por exemplo, Econômico, SUV conforto e Duas rodas). O grupo é a categoria
comercial ligada ao plano; o modelo/ano é a unidade concreta da frota. O gestor
pode duplicar ou editar grupos e pode buscar sugestões de marca/modelo e fotos
de referência no catálogo integrado, sempre revisando a licença antes de
publicar.

A tela operacional da locadora separa disponibilidade, veículos reservados,
reservas pagas e reservas aguardando pagamento. O gestor pode bloquear uma
categoria inteira quando não houver veículos disponíveis; o bloqueio impede
novas reservas, mas preserva a frota e o histórico já existentes.

Tipos de veículo disponíveis no cadastro: carro, SUV, picape, van, motocicleta,
scooter, bicicleta, ônibus, caminhão, motorhome e carro elétrico. O catálogo é
extensível por código, mas o app lista apenas tipos ativos e traduzidos.

Servicos iniciais:

- Lava-jato.
- Guia turistico.
- Transporte.
- Vaga coberta como atributo/filtro.
- Vaga VIP como atributo/filtro.

Regras:

- Servico adicional deve pertencer a um estacionamento.
- Lava-jato parceiro pode se cadastrar na plataforma, mas a lavagem contratada pelo app deve ser executada no local do estacionamento.
- Hoteis, restaurantes e turismo entram como divulgacao/ofertas locais, nao bloqueiam vaga.

## Catálogo de homologação ServiceHub

O seed atual mantém um parceiro público por módulo para testes manuais: um
estacionamento, uma locadora de veículos, um complexo de campos/quadras, uma
agência de turismo e um guia turístico/afiliado. Não são criadas reservas pelo
seed. A agência publica ofertas náuticas, terrestres, aéreas e de passagem;
ofertas sem capacidade ficam fechadas e podem receber pré-reserva em lista de
espera. Fixtures legadas de multi-serviço/Cotia permanecem suspensas e fora do
catálogo público para não poluir a busca.
- Reserva confirmada e paga exibe a ação de rota até o local. O módulo de hotéis
  deve reutilizar a mesma ação para reservas de hospedagem, com destino,
  horário de chegada e confirmação dentro do fluxo de serviços.
- Servico pode ter preco fixo ou regra propria futura.
- Servico contratado deve ser registrado na reserva para faturamento e operacao.
- Taxa da plataforma deve ser calculada por configuracao administrativa, nao hard-coded no app.

## Gestao De Parceiros

Funcionalidades de parceiro:

- Cadastro escolhendo tipo de servico.
- Upload/registro de documentos obrigatorios.
- Status: rascunho, aguardando documentos, aguardando vistoria, aprovado, reprovado, suspenso.
- Cadastro de servicos oferecidos.
- Cadastro de disponibilidade, preco e regras operacionais.
- Visualizacao de reservas e servicos contratados.
- Notificacao de nova reserva/pre-check-in.
- Confirmacao de execucao de servico adicional.

Funcionalidades de gestao ParkHere:

- Separar acesso administrativo por papel: super admin, admin de usuarios/suporte, admin de parceiro e operador.
- Configurar taxas por categoria.
- Aprovar documentos.
- Agendar/registrar vistoria.
- Publicar ou suspender parceiro.
- Destacar estabelecimentos em divulgacao.

## Check-in E Checkout

MVP:

- App gera/valida estado de sessao.
- Portaria pode validar reserva.
- Checkout calcula valor final conforme plano.
- Vagas disponiveis sao atualizadas por eventos de entrada e saida.

V2:

- Leitura de placa.
- Reconhecimento facial.
- Cameras e dispositivos integrados por eventos.
- Validacao automatica com fallback manual.

## Funcionalidades e cotas comerciais por parceiro

O painel de gestao controla por empresa acesso e classificacao gratuita/paga
para dashboard, unidades, mapa/reservas, servicos, equipe, afiliacoes, caixa
basico e Financeiro Pro, conforme a categoria do parceiro. Um servico e uma
unidade sao incluidos; extras possuem valor e quantidade configurados no admin,
solicitacao persistida e aprovacao manual. A API aplica os limites e os
entitlements. Compra automatica, conciliacao, vigencia e webhook permanecem
pendentes do Mercado Pago. Pacotes de operadores continuam no fluxo de cotas
existente; cada unidade adiciona dois operadores conforme a regra atual.

### Conveniência: estoque e operação

O módulo de conveniência é um add-on pago por unidade de serviço e separado dos
serviços extras da reserva. Ele pode ser habilitado para estacionamento,
locadora de veículos e campos/quadras; o módulo de afiliados/guia não possui
PDV. O gestor cadastra categorias, produtos, preço e, opcionalmente,
`stock_quantity`; estoque nulo mantém o produto sem controle de quantidade.
Operadores com turno ativo acessam somente o Ponto de venda, pesquisam por nome
ou código de barras e registram vendas; não editam nem removem produtos. Cada
venda reduz o estoque quando controlado e gera comprovante operacional não
fiscal, além de alimentar os registros de caixa/financeiro.

### Taxas administrativas

Toda taxa deve identificar o serviço ao qual se aplica (`service_type`) e
possui rótulo e descrição em português e inglês. A tela de gestão exibe ambos
conforme o idioma selecionado pelo administrador, evitando taxas genéricas ou
sem contexto.
# Módulos pagos e conveniência

Módulos bloqueados abrem uma página de benefícios antes da contratação. O
parceiro escolhe somente plano mensal recorrente (compromisso mínimo de seis
meses) ou anual. A gestão do app configura preços, limite de parcelas e
descontos por Pix, crédito e débito; a API recalcula o total e o app só libera
o módulo após confirmação do pagamento e da análise prevista pelo fluxo.

Filiais/unidades adicionais usam o mesmo fluxo e destacam gestão centralizada,
separação operacional e relatórios consolidados ou por unidade. Conveniência é
um módulo pago com produtos, categorias, estoque, PDV, troco, fechamento de
caixa e comprovante operacional não fiscal.

## Aluguel de espaços esportivos

Campos e quadras são um serviço próprio do ServiceHub, com disponibilidade por
horário e reserva por unidade. O catálogo inicial suporta society, futebol,
futsal, basquete, vôlei, futevôlei, beach tennis e tênis. Cada espaço possui
capacidade, descrição, preço por hora e bloqueio operacional independente.
O cliente escolhe o horário, paga (simulação no MVP), confirma a chegada e a
saída; após o checkout pode avaliar separadamente atendimento e espaço. Gestor
e operador trabalham no calendário da unidade, respeitando o escopo e as
permissões do parceiro. A operação usa uma visão responsiva de calendário mensal
e timeline diária: cada dia sinaliza reservas confirmadas, pendentes e horários
livres; ao tocar em um horário livre o operador informa campo, início e término
e o total é calculado pela tarifa por hora. A área de reservas ativas lista todos
os campos simultaneamente em uso, cada um com encerramento, tempo restante e
detalhes individuais. Reservas recorrentes ficam pendentes para aprovação do
gestor.

Reservas recorrentes podem repetir semanalmente (por exemplo, todos os sábados)
até uma data limite. Cada ocorrência é validada individualmente; conflitos
impedem a criação. O grupo fica pendente para aprovação do gestor e a rotina de
confirmação 24 horas antes evita cobrança por desistência sem antecedência.

## Modelo comum de serviços

### Departamento pessoal

O drawer do parceiro agrupa Escalas, Planos de férias e Visualização de ponto
em Departamento pessoal. A escala continua sendo a fonte de verdade dos
turnos; o ponto registra a chegada/saída do operador com a geolocalização do
serviço quando ela estiver habilitada. Férias possuem período e validação de
conflitos e ficam isoladas por tenant.

Estacionamento, locação de veículos e locação de campos/quadras são tipos de
serviço equivalentes dentro da conta do parceiro. A tela **Minha empresa** usa
os mesmos cards de gestão para todos: dashboard, gestão de usuários, caixa,
conta de repasse, afiliações, financeiro e gestão do serviço. O card de gestão
do serviço abre a operação específica do tipo selecionado (vagas, frota ou
campos), sem duplicar uma empresa ou criar um menu paralelo.

As taxas de reserva da plataforma seguem o mesmo contrato para todos os tipos
de serviço: taxa do cliente e taxa do parceiro, configuráveis globalmente e
com override por parceiro. A afiliação de guias também é transversal: cada
serviço pode aceitar afiliados e definir a comissão percentual ou fixa por
reserva concluída. Conveniência é um módulo opcional pago por unidade; seu catálogo pode
ser simples ou funcionar como lanchonete/cardápio online quando o serviço
possuir essa operação.
