# Páginas públicas por módulo

`service-landing-generic.html` é a referência visual única. As variações de
conteúdo são apenas os cards e o fluxo de reserva:

| Módulo | Card de serviço | Próxima etapa |
|---|---|---|
| Turismo | passeio/experiência | data, passageiros, pagamento |
| Locadora | veículo/grupo | retirada, devolução, CNH, pagamento |
| Campos e quadras | campo/quadra | data, horário, participantes, pagamento |
| Estacionamento | plano/vaga | data, período, pagamento |
| Conveniência | produto/cardápio | comanda, pagamento |

O Flutter deve reutilizar o componente de landing; estes HTMLs são somente
referência de layout e não são carregados pelo aplicativo.
