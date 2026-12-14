# Modelo de módulos, reservas e comunicação

## Diagnóstico do modelo atual

O código já separa parcialmente os conceitos:

- `tenants`: conta jurídica do parceiro;
- `partner_profiles.service_type`: perfil/categoria do parceiro;
- `rental_companies`, `tourism_units`, `sports_fields` e `parkings`: unidades
  específicas de cada módulo;
- ofertas, veículos, campos e passeios: itens vendidos pela unidade.

O ponto que ainda precisa ser normalizado é o catálogo de módulos. Hoje o tipo
fica repetido em `partner_profiles`, `service_type` de tabelas financeiras e
nas tabelas de cada módulo. Isso dificulta listar matriz/filial de forma
uniforme.

## Tabelas propostas

### `service_module_types`

Catálogo administrável pelo ServiceHub: `code`, `name_pt`, `name_en`, `category`,
`icon_key`, `supports_reservations`, `supports_checkin`, `supports_checkout`,
`supports_sales`, `is_active`.

Exemplos de `code`: `parking`, `vehicle_rental`, `tourism_company`,
`tour_guide`, `sports_field`, `car_wash`, `hotel`, `restaurant` e
`convenience`.

### `partner_service_units`

Vínculo genérico entre conta e módulo: `tenant_id`, `module_type_id`, `name`,
`unit_kind` (`matrix`/`branch`), `parent_unit_id`, endereço, latitude,
longitude, horário, logo, `is_public` e `is_active`.

As tabelas legadas continuam como projeções do módulo durante a migração. Cada
reserva deve guardar `unit_id` e, quando aplicável, `offer_id`; nunca apenas o
nome do parceiro.

### `reservation_display_names`

Nome opcional escolhido pelo titular: `reservation_id`, `reservation_type`,
`display_name`, `created_by_id`, `updated_at`. O número curto continua sendo a
identificação oficial; o nome é apenas apresentação.

### `service_message_templates`

Mensagens configuráveis por unidade e evento: `unit_id`, `event_key`, `channel`
(`email`, `whatsapp`, `push`), `subject`, `body_template`, `is_active`,
`updated_by_id`. Placeholders aprovados devem ser validados, por exemplo:
`{{reservation_number}}`, `{{display_name}}`, `{{partner_name}}`,
`{{service_name}}`, `{{starts_at}}`, `{{payment_status}}`.

O envio real continua dependente de SES/WhatsApp/FCM; a aplicação deve salvar o
evento e renderizar a mensagem mesmo quando o canal estiver desabilitado.

## Detalhes de reserva por perfil

- Cliente: dados da própria reserva, serviço/oferta, unidade, período,
  participantes autorizados, valores e taxa cobrada do cliente.
- Parceiro/gestor/operador: os mesmos dados operacionais, mais pagamento,
  taxa devida pelo parceiro, comissões, transporte, check-in/out e ações
  permitidas pelo cargo.
- Nunca reutilizar a tela operacional do parceiro como tela de cliente.
  O layout pode ser compartilhado, mas o contrato de dados e as ações são
  filtrados por perfil.

## Locação e CNH

CNH é requisito exclusivo do fluxo de locação de veículos presencial. Não deve
ser exigida para estacionamento, turismo, quadras ou outros módulos. Para
estacionamento, ao iniciar a reserva, validar veículo cadastrado; se não
existir, abrir cadastro de veículo e retornar ao passo de reserva após salvar.

## Ordem de implementação

1. Corrigir e testar a compatibilidade `tenant_id`/`company_id` da BP.
2. Criar `service_module_types` e expor catálogo somente para gestão.
3. Criar `partner_service_units` como projeção gradual das unidades atuais.
4. Adicionar nome opcional de reserva e templates de mensagem.
5. Implementar detalhes Flutter por módulo usando o mesmo shell responsivo,
   com permissões e campos específicos de cada serviço.
6. Migrar seeds para criarem uma conta com matriz e filiais explicitamente.
