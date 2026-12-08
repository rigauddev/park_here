# Protótipos ServiceHub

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
