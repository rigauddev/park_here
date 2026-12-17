# Modelo de dados do ServiceHub

Este documento descreve a modelagem efetivamente usada no MVP. A conta do
parceiro, suas unidades/módulos, os serviços publicados e as reservas são
conceitos diferentes. Os nomes legados de estacionamento permanecem por
compatibilidade e não limitam o produto a estacionamentos.

## Conceitos

| Conceito | Tabelas atuais | Regra |
| --- | --- | --- |
| Conta do parceiro | `tenants` | Uma conta pode ter matriz e filiais. |
| Perfil público/documental | `partner_profiles` | Tipo, aprovação, localização e visibilidade. |
| Usuário | `users` | Cliente, gestor, operador, afiliado, guia ou administrador. |
| Unidade/módulo | `parkings`, `rental_companies`, `tourism_units`, `sports_fields` | Configuração e operação próprias; consolidação por `tenant_id`. |
| Serviço/oferta | `parking_services`, `tourism_offers`, veículos, campos e extras | O que o cliente compra ou reserva dentro da unidade. |
| Reserva | tabelas específicas de cada módulo | Cada módulo preserva suas particularidades. |

## Diagrama lógico

```mermaid
erDiagram
    TENANTS ||--|| PARTNER_PROFILES : possui
    TENANTS ||--o{ USERS : administra
    TENANTS ||--o{ PARKINGS : publica
    TENANTS ||--o{ RENTAL_COMPANIES : possui
    TENANTS ||--o{ TOURISM_UNITS : possui
    TENANTS ||--o{ SPORTS_FIELDS : oferece

    PARKINGS ||--o{ PARKING_SERVICES : oferece
    PARKINGS ||--o{ RESERVATIONS : recebe
    PARKINGS ||--o{ SPORTS_FIELDS : unidade_legada
    PARKINGS ||--o{ CONVENIENCE_PRODUCTS : estoque

    RENTAL_COMPANIES ||--o{ RENTAL_VEHICLES : frota
    RENTAL_COMPANIES ||--o{ RENTAL_RESERVATIONS : recebe
    RENTAL_RESERVATIONS ||--o{ RENTAL_CHECKINS : inicia
    RENTAL_RESERVATIONS ||--o{ RENTAL_CHECKOUTS : encerra

    TOURISM_UNITS ||--o{ TOURISM_OFFERS : publica
    TOURISM_OFFERS ||--o{ TOURISM_DEPARTURES : agenda
    TOURISM_OFFERS ||--o{ TOURISM_RESERVATIONS : reserva
    TOURISM_RESERVATIONS ||--o{ TOURISM_PARTICIPANTS : inclui

    SPORTS_FIELDS ||--o{ SPORTS_FIELD_RESERVATIONS : recebe
    SPORTS_FIELD_RESERVATIONS ||--o{ SPORTS_PARTICIPANTS : inclui
    SPORTS_FIELD_RESERVATIONS ||--o{ SPORTS_TEAM_ASSIGNMENTS : escala
    SPORTS_FIELD_RESERVATIONS ||--o{ SPORTS_SKILL_RATINGS : avalia

    USERS ||--o{ RESERVATIONS : titular_ou_criador
    USERS ||--o{ RENTAL_RESERVATIONS : cliente
    USERS ||--o{ TOURISM_RESERVATIONS : cliente_ou_vendedor
    USERS ||--o{ SPORTS_FIELD_RESERVATIONS : titular_ou_criador
    RESERVATIONS ||--o{ PAYMENT_TRANSACTIONS : pagamentos
    RENTAL_RESERVATIONS ||--o{ PAYMENT_TRANSACTIONS : pagamentos
    TOURISM_RESERVATIONS ||--o{ PAYMENT_TRANSACTIONS : pagamentos
    SPORTS_FIELD_RESERVATIONS ||--o{ PAYMENT_TRANSACTIONS : pagamentos
```

## Inventário por domínio

### Conta, acesso e catálogo

- `tenants`, `partner_profiles`, `users`, `partner_documents`;
- `platform_fees`, `partner_platform_fees`, `partner_feature_entitlements`;
- `affiliate_service_links`, `push_device_tokens`, `email_templates`;
- `admin_audit_logs`.

### Estacionamento e conveniência

- `parkings` é o agregado legado da unidade;
- `parking_services` são ofertas/vagas publicadas;
- `reservations` são reservas de estacionamento;
- `parking_convenience_products`, categorias, vendas, comandas e itens
  formam o estoque/POS isolado por unidade.

### Locação de veículos

`rental_companies`, `rental_vehicle_groups`, `rental_vehicles`,
`rental_plans`, `rental_reservations`, `rental_customer_profiles`,
`rental_contracts`, `rental_checkins`, `rental_checkouts`,
`rental_maintenances`, `rental_fines` e `rental_items`.

### Turismo

`tourism_units`, `tourism_offers`, `tourism_departures`,
`tourism_fleet`, `tourism_reservations` e
`tourism_reservation_participants`.

### Campos e quadras

`sports_fields`, `sports_field_reservations`,
`sports_extra_services`, `sports_reservation_participants`,
`sports_team_assignments`, `sports_skill_ratings` e
`sports_field_reviews`.

### Financeiro e pagamentos

`payment_transactions`, `partner_payment_accounts`,
`partner_fee_debts`, `partner_fee_settlements`,
`financial_accounts`, `financial_cost_centers`,
`financial_entries` e `financial_payroll_records`.

## Nomenclatura legada e migração planejada

`parkings` aparece em contratos antigos porque foi o primeiro módulo. Hoje
também é usado como unidade legada para campos/quadras e conveniência. Isso é
dívida de nomenclatura, não regra de negócio.

Não renomear tabelas diretamente em homologação ou produção. Para uma futura
V2, a migração segura é:

1. criar `service_units` como catálogo canônico com `tenant_id`,
   `service_type`, `parent_unit_id`, endereço, horário e publicação;
2. preencher essa tabela a partir das unidades atuais;
3. adicionar `service_unit_id` nas reservas, ofertas e configurações, mantendo
   as FKs antigas durante uma janela de compatibilidade;
4. atualizar API, Flutter, seeds e relatórios;
5. remover nomes legados somente após backup, testes e uma versão compatível.

Toda alteração exige migration Alembic, atualização de
`docs/api-contracts.md`, seeds e testes de leitura/escrita. UUIDs continuam
internos; telas usam nomes de unidade e números curtos de reserva.

## Regras de integridade

- `tenant_id` garante isolamento do parceiro.
- Reserva deve referenciar o titular quando o fluxo exigir cliente.
- Taxas e comissões são congeladas na reserva e não reescrevem o histórico.
- Soft delete preserva reservas, pagamentos, auditoria e documentos.
- Relatórios consolidam por conta ou filtram uma unidade/módulo.

## Validação antes de renomear

- restaurar backup em banco descartável;
- executar `alembic upgrade head`;
- rodar seeds demo e homologação;
- testar reservas de turismo, locação e esportes;
- validar financeiro e afiliados;
- publicar versão compatível antes de remover nomes legados.

