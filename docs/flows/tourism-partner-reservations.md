# Fluxo de reservas — equipe da agência de turismo

Escopo desta etapa: somente o módulo de agência de turismo, na visão de
gestores e operadores do parceiro. Quadras e campos esportivos permanecem no
backlog.

```mermaid
flowchart TD
  A[Menu Reservas] --> B[Calendário de passeios]
  B --> C[Selecionar uma data futura]
  C --> D[Listar passeios e saídas da data]
  D --> E[Listar reservas do passeio]
  D --> F[Solicitações pendentes]
  D --> G[Criar nova reserva]
  G --> H[Wizard: período, passeio e transporte opcional]
  H --> I[Wizard: pesquisar/cadastrar passageiros]
  I --> J[Wizard: forma e status do pagamento]
  J --> K[Wizard: resumo e confirmação]
  K --> L[Reserva aparece no calendário e na gestão]
  L --> M[Check-in/checkout ou conclusão manual autorizada]
```

Regras:

- transporte/saída é opcional na criação e pode ser associado ou alterado
  depois;
- operadores e gestores seguem o mesmo wizard;
- operador não precisa de aprovação adicional para concluir a própria reserva;
- o wizard permite voltar às etapas anteriores sem perder os dados;
- datas passadas não podem ser escolhidas;
- a reserva só passa a concluída após check-in e checkout, ou ação manual
  autorizada pela agência;
- a página pública do cliente não exibe controles operacionais.
