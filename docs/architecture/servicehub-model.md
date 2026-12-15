# ServiceHub — modelagem de conta, módulos e unidades

Este documento é a referência para o MVP e evita misturar conta do parceiro,
módulo/unidade e serviço publicado.

## Regra principal

Uma conta parceira (`tenant`) pode possuir vários módulos de serviço. O primeiro
módulo é a matriz; os demais são filiais da mesma conta, mesmo quando o tipo é
outro. Cada módulo tem inventário, configuração e operação próprios. Financeiro,
usuários, RH, taxas e dashboard podem consolidar a conta ou filtrar uma unidade.

```mermaid
flowchart TD
  T[Conta do parceiro / tenant] --> M[Matriz: primeiro módulo]
  T --> F[Filiais: módulos adicionais]
  M --> C[Configuração da unidade]
  F --> C2[Configuração da unidade]
  C --> G[Gestão do serviço]
  C2 --> G2[Gestão do serviço]
  G --> O[Operação e reservas]
  G2 --> O2[Operação e reservas]
  O --> R[Reserva / pagamento / check-in]
  O2 --> R2[Reserva / pagamento / check-in]
  T --> CONS[Financeiro, RH, taxas e dashboard consolidados]
  R --> CONS
  R2 --> CONS
```

## Três telas que não devem ser confundidas

1. **Configuração do módulo/unidade**: dados da empresa, endereço, cidade,
   geolocalização, horários, aceitar afiliados e visibilidade no mapa. É comum
   a todos os módulos e é acessada no card da unidade.
2. **Gestão do serviço**: cadastro e edição do inventário/serviços publicados
   (passeios, veículos, vagas, quadras, serviços de lava-jato etc.).
3. **Operação**: reservas do dia, disponibilidade, pagamentos, check-in,
   checkout e tarefas do operador.

As telas 2 e 3 continuam específicas do módulo; a tela 1 é o contrato comum.

## Módulos atuais

| Tipo | Agregado de unidade | Serviços publicados |
| --- | --- | --- |
| `parking` | `parkings` | vagas, planos e serviços adicionais |
| `vehicle_rental` | `rental_companies` | veículos e planos de proteção |
| `tourism_company` | `tourism_units` | passeios, passagens, transfers e atrações |
| `sports_field` | `parkings` + `sports_fields` | campos, quadras e serviços extras |
| `car_wash` | `car_wash_units` | serviços de lavagem |

O uso legado de `parkings` para quadras não transforma quadras em
estacionamentos: o par `service_type + unit_id` define o módulo no contrato e na
interface.

## Identidade no mapa e no drawer

- O mapa mostra unidades publicadas, nunca afiliados comuns.
- Guias podem ter localização pública própria e usam marcador de pessoa.
- O drawer lista categorias (Mobilidade, Turismo, Viagens) e unidades conforme
  papel/permissão; ao abrir uma unidade o cliente vai direto à página daquele
  módulo, sem seletor intermediário duplicado.
- Afiliados divulgadores têm página pública, mas não são prestadores no mapa.

## Taxas e receita

No MVP há uma taxa administrativa de reserva para o parceiro (3%) e para o
cliente (1%), configuradas como taxas globais; planos mensais e funcionalidades
pagas são cobranças distintas. Comissões de operador/guia/afiliado pertencem ao
serviço ou à reserva e não devem ser duplicadas como taxa administrativa.

## Homologação e demonstração

Os catálogos separados estão em [homologation-catalog.md](../homologation-catalog.md).
O seed de homologação cria parceiros isolados e sem reservas artificiais; o seed
de demonstração mantém dados ricos para apresentações. Sempre confirme o alvo
antes de executar um seed destrutivo.

## Domínio futuro

O domínio previsto para a aplicação é `app.servicehubstore.com.br`. A troca deve
ser feita por ambiente (DNS, Caddy, URLs de API e links de ativação), nunca
hardcoded nas telas.
