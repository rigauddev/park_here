# Protótipos ServiceHub

## Vocabulário usado nas telas

Conta/parceiro é a empresa. Módulo/unidade é o tipo de serviço contratado
(por exemplo, Agência de turismo ou Estacionamento). Serviço/oferta é o item
vendido pela unidade (por exemplo, Volta à Ilha). A tabela de afiliados deve
sempre distinguir os três níveis; comissão de oferta é diferente de taxa da
plataforma.

Os arquivos desta pasta são referências de apresentação e de implementação.
Eles descrevem a composição visual, os estados e o fluxo antes da replicação
no Flutter.

## Reserva assistida de turismo

- [Desktop, tablet, mobile e dobráveis](tourism-operator-reservation.html)
- Visão: operador/gestor do parceiro.
- Passageiro 2 não aparece inicialmente; surge somente após **Adicionar
  passageiro**.
- Etapas: período, passeio/transporte, passageiros, pagamento, resumo e
  conclusão.

### Pontos responsivos

- Desktop largo: calendário e detalhes lado a lado.
- Tablet e celular: cartões em coluna, com ações ocupando a largura disponível.
- Dobráveis: quando o Flutter informa uma dobradiça pela
  `MediaQuery.displayFeatures`, a tela evita atravessar a área de obstrução e
  usa uma coluna rolável.

A referência segue as recomendações de layout adaptativo do Flutter e deve ser
validada em uma janela redimensionável antes da publicação.

## Telas de gestão

- [Tela de Reservas](tourism-reservations-page.html): calendário, saídas e
  tabela de reservas.
- [Gestão de passeios](tourism-offers-management.html): tabela de passeios e
  detalhe editável, incluindo comissão do afiliado.
- [Gestão de ofertas (campos completos)](tourism-offers-management-v2.html):
  referência atualizada com executor, cobrança por pessoa/reserva, comissões,
  transporte, combustível e itinerário estruturado.
- [Afiliados do parceiro](partner-affiliates.html): duas tabelas separadas,
  afiliados ativos e solicitações de afiliação.
- [Gestão de reservas turísticas](tourism-reservations-management.md): entrada
  única do menu Reservas, com calendário, tabela e criação assistida.
- [Afiliados do parceiro](partner-affiliates-management.md): tabela de
  vínculos, solicitações e dashboard separado da área de guia/afiliado.

### Rota no aplicativo

Para usuários do parceiro turístico, o caminho é **Menu do parceiro → Reservas**.
Essa entrada abre a tela Flutter `TourismServicesPage` em modo de gestão/vendas:
o calendário e a lista de passeios ficam na primeira aba; a segunda aba é
**Gestão de reservas**. Ao selecionar um passeio e pressionar **Criar nova
reserva**, a reserva assistida é aberta em sequência, sem exigir aprovação
adicional do operador.

## Notificações

- [Central de notificações do usuário](notifications-center.html): lista única
  de avisos de reservas, pagamentos e mensagens, com filtros e estado não lido;
  em telas estreitas os filtros rolam horizontalmente.
- [Configurações de notificações do parceiro](partner-notification-settings.html):
  ativa/desativa eventos por módulo e edita push, assunto, corpo do e-mail e
  contato de suporte. Sem personalização, o sistema usa o template padrão e o
  contato cadastrado do parceiro.

Esses arquivos são referências visuais para as telas Flutter; não são rotas
HTML do aplicativo.

### Serviços públicos por categoria

O item **Serviços** do cliente é dividido em três contextos: Mobilidade
(estacionamento, locadora e lava-jato), Turismo (agência e guia) e Esportes
(campos e quadras). Cada card abre diretamente a página da unidade escolhida;
não existe uma segunda tela para escolher novamente o parceiro.
