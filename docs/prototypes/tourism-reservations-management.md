# Turismo — Gestão de reservas

## Entrada

`Minha empresa → Turismo → Reservas` (ou `Reservas` no drawer do parceiro)
abre `TourismReservationsManagementPage`. A tela não abre o mapa de vagas nem
um seletor de módulos.

## Estrutura responsiva

- Cabeçalho com o nome da unidade turística e ação `Criar nova reserva`.
- Aba **Calendário**: datas com saídas cadastradas; ao escolher uma data, lista
  cada passeio e sua embarcação/veículo opcional.
- Aba **Gestão de reservas**: filtros por passeio, operador, cliente, data e
  status de pagamento; cada linha oferece `Ver detalhes`.
- O detalhe abre no próprio fluxo e mostra passageiros, pagamento, operador,
  transporte associado e ações permitidas.
- Em telas estreitas, a tabela vira cartões empilhados; os mesmos filtros ficam
  em um painel recolhível. O fluxo funciona em celular, tablet e dobráveis.

## Nova reserva assistida

Ao clicar em `Criar nova reserva`, abre o protótipo
`tourism-operator-reservation.html`: passeio/data → passageiros pesquisados por
CPF (ou pré-cadastro) → transporte opcional → valores/pagamento → confirmação.
O operador conclui o fluxo sem aprovação adicional.
