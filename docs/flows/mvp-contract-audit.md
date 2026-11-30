# Auditoria de contratos Frontend ↔ Backend — MVP

Data da revisão: 30/11/2026.

## Regra de revisão

Cada fluxo deve declarar estado de carregamento, vazio, erro e sucesso no
Flutter; o backend recalcula valores, limita o tenant/unidade e devolve somente
os campos necessários à tela. Respostas financeiras não expõem CPF, contatos,
tokens, MFA ou dados de cartão.

## Fluxos auditados

| Fluxo | Flutter | API | Situação | Observação |
| --- | --- | --- | --- | --- |
| Turismo: criar pré-reserva | `TourismServicesPage` | `POST /tourism/reservations` | Compatível | capacidade e passageiros validados no servidor |
| Turismo: registrar forma | `TourismServicesPage` | `POST /tourism/reservations/{id}/payment-intents` | Ajustado | sem QR/link/falsa confirmação até Mercado Pago |
| Turismo: operação | `TourismOperationsPage` | reservas, saídas, check-in, QR | Compatível | limitado à unidade autorizada |
| Locação: catálogo/reserva | `RentalCompanyPage` | disponibilidade + reservas | Compatível | valor e taxa são calculados no servidor |
| Locação: registrar forma | `RentalCompanyPage`, `RentalReservationsPage` | `POST /rentals/reservations/{id}/pay` | Ajustado | endpoint legado agora só registra método |
| Financeiro: livro-caixa | `PartnerFinancialPage` | contas, centros, lançamentos | Compatível | conta é obrigatória e pertence ao tenant |
| Financeiro: folha | aba Folha | `/partners/financial/payroll` | Novo | despesa entra apenas quando marcada como paga |

## Pendências deliberadas antes do Mercado Pago

1. Webhook autenticado para mudar `payment_status` para `paid`.
2. QR Code PIX e link de cartão emitidos pelo provedor, nunca pelo app.
3. Split/repasses financeiros apenas após transação conciliada.
4. Confirmação operacional de retirada/check-in deve continuar bloqueada por
   pagamento quando a política do serviço exigir quitação.

## Roteiro mínimo de validação manual

1. Gestor cria uma conta financeira e uma folha; confirme que ela aparece em
   **A pagar** e não no livro-caixa.
2. Marque a folha como paga; confirme uma única saída no livro-caixa.
3. Cliente cria pré-reserva turística ou de locação, escolhe PIX/cartão e
   confirma que aparece **Forma de pagamento registrada**, sem QR/link.
4. Recarregue as telas: método persiste, mas a reserva não aparece como paga.
5. Tente acessar dados de outra unidade/tenant com operador: deve retornar
   acesso negado ou lista vazia, nunca dados de terceiros.
