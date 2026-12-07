# Turismo — fluxo operacional consolidado

## Cliente

1. Seleciona o parceiro no mapa e acessa diretamente a página do serviço.
2. Seleciona uma data disponível; datas bloqueadas/lotadas não permitem reserva.
3. Escolhe passeio, quantidade e passageiros; o primeiro passageiro é buscado
   por CPF antes de abrir o pré-cadastro.
4. Reserva normal segue, na mesma jornada, para o pagamento simulado. Sem
   confirmação do pagamento, não há garantia de vaga.
5. Passeio particular substitui o botão de reserva por **Falar com um agente**,
   cria uma pré-reserva e abre o WhatsApp do parceiro. Depois da negociação,
   a equipe informa o valor e o cliente paga em Minhas reservas.

## Operador/gestor

1. Calendário → passeio/saída → passageiros → transporte opcional → resumo →
   pagamento, sem sair da jornada.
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

## Fluxograma do MVP

```mermaid
flowchart TD
    A[Mapa] --> B[Página do serviço do parceiro]
    B --> C[Data disponível]
    C --> D{Tipo de atendimento}
    D -->|Reserva normal| E[Passageiros]
    E --> F[Pagamento simulado]
    F --> G{Pagamento confirmado?}
    G -->|Sim| H[Reserva confirmada]
    G -->|Não| I[Pagamento pendente]
    D -->|Passeio particular| J[Pré-reserva]
    J --> K[WhatsApp do parceiro]
    K --> L[Equipe informa valor e condição]
    L --> M[Cliente paga em Minhas reservas]
    M --> G
    N[Operador/Gestor] --> O[Calendário]
    O --> P[Passeio + transporte opcional]
    P --> Q[CPF do cliente]
    Q --> R{Cliente existe?}
    R -->|Sim| S[Carregar dados]
    R -->|Não| T[Pré-cadastro do cliente]
    S --> U[Passageiros e resumo]
    T --> U
    U --> V[Pagamento na mesma jornada]
    V --> H
```
