# Fluxo de indicação de afiliados

## Papéis

- **Afiliado:** só divulga serviços de parceiros que o aprovaram. Não cria
  passeios, não opera reservas e não acessa escala, ponto, caixa ou frota.
- **Guia turístico:** papel diferente. Pode divulgar parceiros aprovados e
  publicar passeios próprios simples.

## Jornada

```mermaid
flowchart LR
  A[Afiliado aprovado] --> B[Empresas parceiras]
  B --> C[Gerar link]
  C --> D[Página inicial do serviço]
  D --> E[Cliente inicia reserva]
  E --> F[Request preserva affiliate e ref_link]
  F --> G[Reserva paga/confirmada]
  G --> H[Comissão a receber]
```

## Contrato do link

`GET /partners/affiliate/links` retorna uma URL no formato:

```text
/services/{service_type}/{service_unit_id}?affiliate={affiliate_code}&ref_link={affiliate_service_link_id}
```

O link abre a página inicial do serviço parceiro. O app deve manter os dois
parâmetros durante a navegação e enviá-los na criação da reserva. O backend
deve validar o vínculo aprovado antes de creditar comissão: um código digitado
ou link adulterado não é suficiente.

## Atribuição e pagamento

O código na URL não pode ser a única evidência. Antes do pagamento, a API deve
resolver o vínculo aprovado e congelar na reserva:

- `affiliate_user_id`;
- `affiliate_service_link_id`;
- modalidade e valor da comissão;
- regra de cancelamento/reversão;
- status de repasse.

O webhook autenticado do provedor de pagamento é a única origem para converter
uma pré-reserva em reserva paga e liberar uma comissão. A interface não confirma
comissão e não aceita valores calculados pelo cliente.

Para split, o parceiro precisa autorizar a conta recebedora no provedor via
OAuth/KYC. Até a modalidade 1:N estar habilitada contratualmente no Mercado
Pago, a comissão do afiliado fica em conta a pagar no Financeiro; não se deve
prometer transferência automática ao afiliado no momento da cobrança.

## Telas

1. **Minhas indicações:** métricas, serviços já aprovados e CTA de gerar link.
2. **Empresas parceiras:** marketplace dos serviços aprovados, filtro por tipo
   e detalhe da comissão.
3. **Minha página pública:** prévia e URL compartilhável, contendo somente os
   parceiros selecionados pelo afiliado.
