# Financeiro Pro — folha de pagamento

## Objetivo

Permitir ao gestor controlar valores a pagar aos colaboradores sem confundir
competências futuras com dinheiro já movimentado.

```mermaid
flowchart LR
  A[Gestor cria folha por competência] --> B[Pendente / contas a pagar]
  B --> C[Seleciona conta financeira]
  C --> D[Marcar folha como paga]
  D --> E[Saída única no livro-caixa]
  E --> F[Relatórios: folha, contas, serviços e consolidado]
```

## Regras

- Uma folha contém colaborador, competência `AAAA-MM`, bruto, descontos,
  líquido, vencimento, conta de saída e centro de custo.
- Criar folha não cria uma saída financeira.
- Somente **Marcar paga** gera uma saída `Folha de pagamento` no livro-caixa.
- A ligação `financial_payroll_records.financial_entry_id` garante que uma
  folha não gere duas despesas por reenvio/retry.
- Ação disponível somente ao gestor com `financial_management` ativo.

## API

- `GET /partners/financial/payroll?competence=AAAA-MM`
- `POST /partners/financial/payroll`
- `POST /partners/financial/payroll/{id}/pay`

## Critérios de aceite

1. Folha pendente aparece em contas a pagar e não muda o saldo do livro-caixa.
2. Ao pagar, cria uma única despesa na conta selecionada.
3. Não é possível pagar folha cancelada ou de outro tenant.
4. Os valores líquido, bruto e desconto permanecem auditáveis.
