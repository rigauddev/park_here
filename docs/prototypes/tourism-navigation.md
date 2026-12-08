# Navegação do módulo Turismo

## Entrada do parceiro

Para um parceiro com uma unidade `tourism_company` (matriz ou filial), o
drawer mostra uma única seção **Turismo**. A seção não abre um seletor genérico
de serviço: cada ação já respeita a unidade selecionada.

| Item | Tela | Permissão |
| --- | --- | --- |
| Operação do passeio | acompanhamento do passeio, rota, itinerário, embarcação, participantes, QR/check-in e encerramento | gestor e operador |
| Reservas | calendário, lista de reservas/pré-reservas e gestão posterior | gestor e operador |

Gestores também encontram esses mesmos atalhos em **Minha empresa**, no card da
unidade Turismo. O card **Gestão do serviço** abre o cadastro/edição dos
passeios; o card **Reservas de passeios** abre a área de reservas, sem criar uma
terceira tela de cadastro.

## Fluxo de reservas

```text
Drawer > Turismo > Reservas
        ├─ selecionar data
        ├─ selecionar passeio/saída (inclui transporte quando houver)
        ├─ buscar passageiro por CPF
        │    ├─ encontrado: reutilizar dados do cliente
        │    └─ não encontrado: pré-cadastro e ativação posterior
        ├─ adicionar passageiros
        ├─ reservar (operador/gestor) ou reservar (cliente)
        ├─ pagamento simulado no MVP / provedor no próximo bloco
        └─ lista de reservas, detalhes, edição e acompanhamento operacional
```

O operador e o gestor percorrem o fluxo continuamente, sem aprovação adicional
da própria reserva. A pré-reserva é usada no fluxo de negociação iniciado pelo
cliente (por exemplo, passeio particular); ela só se torna reserva conforme a
regra de pagamento configurada.

## Visibilidade por perfil

- **Gestor:** operação, reservas, gestão de passeios, configurações e relatórios.
- **Operador:** operação e reservas da unidade atribuída; não vê configurações
  administrativas nem relatórios restritos.
- **Cliente:** página pública do serviço, calendário disponível e Minhas
  reservas; não vê o drawer operacional.
- **Afiliado/guia:** workspace de indicações separado; não herda operação da
  agência.

O menu operacional não depende de turno aberto para Turismo: operadores com
escala diária e operadores cadastrados sem necessidade de escala podem acessar
as duas telas do módulo. Outros módulos continuam respeitando sua regra de
turno e permissão.

## Protótipos de referência

- [`tourism-operator-reservation.html`](tourism-operator-reservation.html) —
  criação assistida por etapas.
- [`tourism-reservations-page.html`](tourism-reservations-page.html) —
  calendário e lista de reservas.
- [`tourism-reservations-management.md`](tourism-reservations-management.md) —
  gestão e filtros.

Os protótipos são referências de layout; o Flutter é a implementação de
produção e deve preservar os mesmos estados, permissões e ações.
