# Registro de forma de pagamento — MVP

## Decisão de escopo

Até a integração autenticada com Mercado Pago, o aplicativo **não inicia PIX,
link de cartão, débito ou crédito** e não altera uma reserva para paga por um
clique do cliente. A tela apenas registra a forma escolhida e, quando houver,
a referência da maquininha/comprovante para conferência da equipe.

```mermaid
flowchart TD
  R[Pré-reserva criada] --> F[Cliente ou operador escolhe forma]
  F --> M[Forma registrada: PIX, crédito, débito, presencial]
  M --> P[Reserva permanece aguardando confirmação]
  P --> W[Webhook Mercado Pago - próximo bloco]
  W --> C[Pagamento confirmado e registro financeiro]
```

## Regras

- `payment_method` é uma preferência/registro operacional no MVP; não prova
  quitação.
- `payment_status=method_registered` não é `paid` e não libera retirada,
  check-in ou repasse.
- Dados de cartão e CVV nunca são enviados nem persistidos pelo ServiceHub.
- Um comprovante anexado é evidência para conferência; não confirma a
  transação automaticamente.
- O Mercado Pago será a única origem automática para `paid`, repasse e split.

## Impacto por módulo

| Módulo | Ação atual | Estado financeiro |
| --- | --- | --- |
| Turismo | registra a forma/valor previsto | pré-reserva pendente |
| Locação veicular | registra a forma e modalidade | reserva pendente; não confirma nem bloqueia repasse |
| Estacionamento e quadras | manter fluxo atual até a revisão do contrato de pagamento | não criar confirmação simulada nova |

## Critérios de aceite

1. Nenhuma tela exibe QR Code ou link fictício.
2. Registrar a forma de pagamento não muda o status para `paid`.
3. Financeiro considera receita apenas após futura confirmação autenticada.
4. A API mantém resposta compatível para o Flutter enquanto o provedor não é
   ativado.
