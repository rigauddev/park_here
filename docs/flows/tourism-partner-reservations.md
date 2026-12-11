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
  G --> H[Wizard 1: período e passeio]
  H --> I[Wizard 2: pesquisar/cadastrar passageiros]
  I --> J[Wizard 3: transporte opcional]
  J --> K[Wizard 4: forma e status do pagamento]
  K --> L[Wizard 5: resumo com valor total]
  L --> M[Wizard 6: concluído]
  M --> N[Reserva aparece no calendário e na gestão]
  N --> O[Check-in/checkout ou conclusão manual autorizada]
```

Regras:

- transporte/saída é opcional na criação e pode ser associado ou alterado
  depois;
- operadores e gestores seguem o mesmo wizard;
- operador não precisa de aprovação adicional para concluir a própria reserva;
- o wizard permite voltar às etapas anteriores sem perder os dados;
- cada etapa valida seus campos antes de avançar; CPF duplicado na mesma
  reserva e e-mail preenchido em formato inválido são bloqueados no formulário;
- a busca por CPF consulta somente clientes globais e preenche os dados
  encontrados; se não houver cadastro, os dados informados são usados no
  pré-cadastro da reserva;
- o total do resumo é calculado pelo preço do passeio (por pessoa ou por
  reserva) multiplicado pela quantidade de passageiros;
- a etapa de conclusão permanece na mesma tela e exibe o número curto da
  reserva; não há aprovação adicional para reservas criadas pela equipe;
- datas passadas não podem ser escolhidas;
- a reserva só passa a concluída após check-in e checkout, ou ação manual
  autorizada pela agência;
- a página pública do cliente não exibe controles operacionais.
