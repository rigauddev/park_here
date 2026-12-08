# Agência de turismo — fluxo de reservas do MVP

## Conceitos

- **Unidade turística:** empresa/agência do parceiro, com endereço, horário e
  configurações comuns.
- **Oferta:** o que é vendido: passeio, passagem terrestre, marítima ou aérea.
- **Saída:** ocorrência vendável de um passeio em uma data e horário, operada
  por uma embarcação/veículo específico e com capacidade própria. Uma oferta
  pode ter várias saídas simultâneas.
- **Passageiro:** pessoa registrada na reserva. Cada passageiro guarda o
  operador que realizou a venda e, quando houver, o código do afiliado.

## Estados

| Situação | Significado |
| --- | --- |
| `pending_whatsapp` | pré-reserva criada para atendimento do agente. |
| `pending_payment` | valor definido, aguardando PIX, link, cartão presencial ou comprovante. |
| `confirmed` | pagamento integral confirmado pelo provedor ou equipe autorizada. |
| `checked_in` | passageiro/saída conferidos pela equipe. |
| `completed` | passeio concluído. |
| `waitlist` | aguardando vaga em saída lotada. |
| `cancelled` | cancelada. |

Pagamento `partial` mantém a reserva em `pending_payment`; só `paid` permite
transição para `confirmed`. A confirmação de pagamento nunca é inferida da
navegação do aplicativo.

## Regras de reserva

1. O cliente vê somente datas e saídas que tenham vagas, sem a quantidade
   numérica de vagas no catálogo público. A equipe interna vê os números para
   planejar a operação.
2. Uma saída tem veículo/embarcação, data, hora e capacidade própria; quatro
   barcos para o mesmo passeio são quatro saídas independentes.
3. A quantidade selecionável é limitada ao saldo daquela saída. Ao acabar,
   o cliente ou a equipe pode criar entrada na lista de espera daquela saída.
4. Primeiro passageiro precisa de nome, CPF e contato; contato dos demais é
   opcional. O CPF permite associar a reserva à conta quando ela existir.
5. Código promocional e código de afiliado são distintos e auditáveis. A
   comissão é calculada no servidor a partir da configuração da unidade e da
   venda atribuída ao operador/afiliado.
6. A equipe pode acrescentar passageiros a uma pré-reserva já aberta, sempre
   respeitando a lotação e criando novo valor pendente.

## Pagamentos no MVP

O painel pode gerar uma intenção de pagamento por PIX, cartão/link ou
pagamento presencial. O QR, o código copia-e-cola, o link e o anexo de
comprovante serão entregues pelo adaptador de pagamento. Até o retorno
autenticado do provedor, o sistema apenas mostra **aguardando confirmação**.

## Permissões

- Cliente: consultar disponibilidade, criar reserva normal, pagar e acessar as
  próprias reservas. Pré-reserva só é criada pelo botão de passeio particular,
  que abre o atendimento via WhatsApp.
- Operador: consultar calendário, abrir pré-reserva, inserir passageiros,
  iniciar cobrança, conferir embarque e ver somente suas vendas.
- Gestor: inclui permissões do operador e gerencia unidade, horário, frota,
  passeios, saídas, cotas de passagens, afiliados, regras e relatórios.

## Critérios de aceite

- Duas saídas do mesmo passeio e dia podem receber reservas até suas próprias
  capacidades, sem interferência entre si.
- Uma pré-reserva com pagamento parcial não pode ser embarcada.
- A lista de espera é específica da saída escolhida.
- O relatório do gestor separa passageiro/venda por operador e por afiliado.
- A tela do operador não expõe criação, edição ou exclusão de passeios.

## Jornada contínua de pagamento

Para operador/gestor, a criação e o pagamento são uma única jornada:

```mermaid
flowchart LR
    A[Selecionar passeio] --> B[Buscar CPF]
    B --> C[Carregar ou pré-cadastrar cliente]
    C --> D[Passageiros e transporte opcional]
    D --> E[Resumo]
    E --> F[Pagamento simulado]
    F --> G[Reserva concluída]
```

O operador não passa por aprovação da própria reserva e não precisa sair para
encontrá-la novamente na lista. A confirmação definitiva depende do registro
do pagamento simulado.

## Entrada no painel do parceiro

O item **Reservas** do menu principal abre diretamente esta jornada quando o
parceiro possui uma única unidade turística. A tela reúne o calendário, os
passeios/saídas do dia e o botão **Criar reserva**, que abre a reserva assistida.
Quando o parceiro possui unidades de módulos diferentes, o seletor de unidade é
mantido para evitar misturar turismo com outro serviço.

## Cargos dos usuários do parceiro

O cadastro de usuários do parceiro usa os cargos existentes no domínio:

- **Gestor:** gerencia a unidade, configura passeios e acessa relatórios;
- **Operador:** cria e acompanha reservas conforme as permissões atribuídas.

O gestor pode criar até quatro usuários gestores. O cargo Operador continua com
comissão, salário, permissões e regra de abertura de turno; esses campos não são
exibidos para Gestor.
