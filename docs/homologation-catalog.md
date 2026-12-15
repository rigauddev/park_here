# Catálogo de homologação

Este catálogo é criado por `python -m app.scripts.seed_homologation`. Ele não
é o catálogo rico de apresentação: `python -m app.scripts.seed_demo` é o seed
separado que inclui atividade concluída, reservas e vendas de conveniência.
Registros de demonstração mantidos para integridade referencial ficam
inativos no seed de homologação e não aparecem no mapa.

O comando `python -m app.scripts.seed_homologation` recria o cenário usado nos
testes manuais. O catálogo é isolado por conta: cada parceiro tem seu próprio
módulo/unidade e não herda passeios, veículos ou quadras de outro parceiro.

| Parceiro | Módulo | Usuário gestor | Local do seed |
| --- | --- | --- | --- |
| ParkHere Valença | Estacionamento | `gestor@parkhere.test` | Valença-BA, Centro |
| BP Empreendimentos | Locação de veículos | `bpimports@servicehub.com` | Valença-BA, Centro |
| This is Morro | Agência de turismo | `felipecesarmsp@gmail.com` | Morro de São Paulo, Cairu-BA |
| Lolli Turismo | Agência de turismo | `lolliturismo@gmail.com` | Valença-BA, Centro |
| Elite Associações | Campos e quadras | `gestor.esportes@servicehub.test` | Valença-BA, Centro |
| Associação Atlética Ituana | Campos e quadras | `ituelitegroup@gmail.com` | Valença-BA, Centro |
| ServiceHub Lava-Jato Valença | Lava-jato | `gestor.lavajato@servicehub.test` | Valença-BA |

Todos os usuários de homologação usam a senha `123456`. O seed não cria
reservas de demo. O seed de demonstração é separado e deve ser executado apenas
em uma base descartável.

## Taxas

As reservas usam somente as duas taxas administrativas canônicas:

- `reservation_customer`: 1% sobre o total, apresentado ao cliente;
- `reservation_partner`: 3% sobre o total, contabilizado como devido pelo
  parceiro.

Comissões de operador/afiliado, cancelamento e serviços adicionais são regras
distintas e não são outra taxa administrativa de reserva. Os overrides de
parceiro podem ser editados no painel, mas mantêm esses mesmos códigos para
evitar duplicidade.
