# Reserva assistida de locação

![Storyboard das seis etapas](rental-assisted-reservation-storyboard.svg)

Esta referência visual é a fonte de verdade para a reserva criada por gestor
ou operador. A ordem obrigatória é: período, cliente e CNH, veículo disponível,
resumo, pagamento e contrato/retirada. Não existe etapa de aprovação do parceiro
quando a própria equipe da locadora registra a reserva.

## Regras de interface

- Web: painel central em duas colunas depois do resumo; barra lateral apenas
  para operações da locadora.
- Mobile: uma etapa por vez, barra de progresso horizontal com rolagem e ação
  principal fixa no rodapé.
- Após o pagamento, o PDF abre na prévia de impressão do navegador e contém
  dados do cliente, período, veículo, cobertura e termos da locadora.
- A retirada só pode começar após pagamento confirmado e aceite presencial do
  contrato; a foto do condutor pertence à vistoria de retirada.
