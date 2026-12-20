# Fluxo completo da conveniência

```mermaid
flowchart TD
  A[Gestor: Produtos cadastrados] --> B[Nome, descrição, foto, preço e setor]
  B --> C[Cardápio do dia / dia da semana]
  C --> D[Seleciona produtos cadastrados]
  D --> E[Publica bar e cozinha]
  F[Cliente abre menu na reserva/comanda] --> G[Seleciona itens]
  G --> H[Envia pedido]
  H --> I[Fila do garçom]
  H --> J[Fila do bar]
  H --> K[Fila da cozinha]
  I --> L[Entrega e atualização da comanda]
  J --> L
  K --> L
  L --> M[Fecha comanda]
  M --> N[Frente de caixa: pagar]
  N --> O[Venda e comprovante]
```

## Cliente com conta e visitante

- Cliente autenticado abre o QR Code, vê o cardápio e adiciona itens à própria
  comanda. O pedido é enviado para bar/cozinha.
- Visitante sem conta vê somente o cardápio. A página mostra **Cadastrar-se
  para pedir** e **Ver cardápio**; ao escolher cadastro, segue para o cadastro
  normal de cliente do app. Se escolher apenas visualizar, o garçom registra o
  pedido no caixa informando a mesa.
- O garçom pesquisa a comanda por CPF (ou mesa quando não há cadastro), abre a
  comanda existente e acrescenta itens sem criar uma segunda comanda.

## Estados dos itens e responsabilidades

1. `new`: pedido recebido; garçom ou caixa aceita ou recusa. A recusa exige
   motivo e retorna uma mensagem para o cliente.
2. `accepted`: o sistema separa os itens por setor e imprime na fila correta.
3. `preparing`: cozinha/bar iniciou o preparo.
4. `ready`: todos os itens daquele setor estão prontos para servir.
5. `served`: garçom retirou/entregou o item.
6. Serviço parcial: o garçom escolhe itens entregues; os demais continuam em
   `preparing` ou `ready`. A comanda permanece em `ready` até todos os itens
   ficarem `served`, evitando criar um quinto status financeiro.

O cartão da fila tem número da comanda, usuário, mesa opcional, reserva
opcional, tempo decorrido e setor. A transição aparece com animação curta e
atualiza a fila sem perder o pedido.

### Referências de UX

O menu usa fotografia grande, categorias horizontais e busca para reduzir a
quantidade de telas; esse padrão é recomendado em referências de cardápio
digital como [Toast](https://pos.toasttab.com/blog/on-the-line/digital-menu) e
[Qrispy](https://getqrispy.com/en/features/menu-templates). A fila segue o
modelo `new → preparing → ready → completed` de um KDS, documentado pelo
[OXOCO](https://app.oxoco.com/docs/kds/workflow).

O modo local funciona na rede interna: o servidor local mantém catálogo,
comandas e fila quando a internet cai; sincronização, notificações externas e
transmissão fiscal ficam pendentes até a conexão voltar.

## Abordagem offline homologável

- Um computador da unidade executa o ServiceHub Local na rede Wi-Fi/Ethernet.
- Tablets do caixa, garçom e cozinha apontam para o endereço local do servidor;
  o cardápio público também pode abrir por QR Code nessa rede.
- Produtos, cardápio, comandas, estados dos itens e vendas são gravados localmente
  com identificador e horário de operação.
- Cada operação recebe `pending_sync` quando não há internet. O sincronizador
  envia eventos em ordem quando a nuvem volta, usando idempotência para não
  duplicar venda ou item.
- Sem conexão não se confirma split, pagamento online, push externo ou emissão
  fiscal. O operador pode registrar pagamento presencial e o sistema marca a
  transmissão para depois.
- A tela mostra “Servidor local”/“Sincronização pendente” e oferece retry;
  nenhuma ação operacional depende do botão de geolocalização ou de uma página
  externa.
