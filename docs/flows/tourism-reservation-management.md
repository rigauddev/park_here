# Turismo — fluxo operacional consolidado

## Cliente

1. Seleciona a data disponível; datas bloqueadas/lotadas não permitem compra.
2. Lista apenas os passeios daquela data e oculta campos não preenchidos pelo
   parceiro (vagas, combustível, preço ou transporte).
3. Escolhe passeio, quantidade e passageiros; o primeiro passageiro é buscado
   por CPF antes de abrir o pré-cadastro.
4. Reserva normal segue para pagamento; pré-reserva segue para negociação e
   aceite do operador. Sem confirmação do pagamento, não há garantia de vaga.

## Operador/gestor

1. Calendário → passeio/saída → passageiros → transporte opcional → resumo.
2. Informa forma/status de pagamento no MVP e conclui a reserva sem aprovação
   adicional quando o autor é operador autorizado.
3. A tela de Gestão de reservas é uma tabela filtrável por passeio, passageiro,
   operador e data; “Ver detalhes” abre o painel lateral com pagamento,
   transporte, itinerário e histórico.
4. Gestão de serviços é o catálogo administrativo: criar, editar, clonar e
   excluir passeios e seus dados. Não é a mesma tela da operação diária.

## Critérios de aceite

- reserva criada pelo cliente aparece em “Minhas reservas” e na gestão do
  parceiro;
- operador consegue abrir detalhes e associar transporte depois;
- campos vazios não aparecem nos cards públicos;
- confirmação/fechamento de diálogo sempre encerra o modal e atualiza a lista.
