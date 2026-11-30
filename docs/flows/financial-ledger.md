# Livro-caixa e recorrências financeiras

## Regra atual do MVP

Todo lançamento manual de receita ou despesa precisa apontar para uma conta
financeira ativa da própria empresa. A conta identifica a origem/destino do
valor (`caixa`, banco, carteira Pix, recebíveis de cartão ou outra) e o centro
de custo classifica o motivo do lançamento.

```mermaid
flowchart LR
  A[Gestor abre Financeiro Pro] --> B[Cria ou seleciona conta financeira]
  B --> C[Escolhe centro de custo]
  C --> D[Registra receita ou despesa]
  D --> E[Livro-caixa por conta e serviço]
  E --> F[Relatório consolidado]
```

## Próxima etapa: cobranças recorrentes

Esta etapa fica após a estabilização dos fluxos de reserva, retirada e
devolução da locadora. Ela não deve gerar lançamentos duplicados nem cobrar o
cliente sem uma confirmação de pagamento do provedor.

### Requisitos

- Centro de custo pode receber uma regra recorrente de receita ou despesa.
- Frequências: mensal, semanal, anual e personalizada por dia do mês.
- Uma regra contém conta financeira, centro de custo, serviço/unidade opcional,
  valor, vencimento, descrição e status ativa/pausada.
- A rotina cria um lançamento `pending` na data de vencimento; apenas
  confirmação manual ou webhook do provedor muda o lançamento para `completed`.
- Cada ocorrência armazena a chave da regra e uma competência (`YYYY-MM`) com
  índice único, impedindo repetição quando a rotina for reexecutada.
- Relatórios separam previstas, vencidas, pagas e canceladas por conta, centro
  de custo, unidade e serviço.

## Critérios de aceite

- Uma despesa manual não é salva sem conta financeira válida do tenant.
- Quando ainda não houver conta, a tela de lançamento oferece “Criar conta
  financeira” e retorna ao formulário após a criação.
- O financeiro preserva a conta associada a movimentos antigos mesmo que a
  conta seja desativada depois.
- Regras recorrentes não fazem cobrança real no MVP sem confirmação autenticada
  do provedor de pagamento.
