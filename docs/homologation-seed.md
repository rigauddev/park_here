# Seed de homologação

O seed local cria um cenário pequeno e repetível para os testes manuais:

- um parceiro de estacionamento e um estacionamento 24 horas em Valença-BA;
- três operadores, um gestor, um cliente e um administrador do sistema;
- veículo e cartão de teste do cliente;
- um parceiro de locação de veículos separado, com frota, planos e regras de homologação;
- a locadora `BP Empreendimentos` também inclui Palio 2015 (R$ 300/dia), Polo
  Track 2024 (R$ 350/dia), Polo Comfortline Automático 2020 (R$ 430/dia),
  Strada Freedom 2024 (R$ 400/dia) e Fazer 150, Factor 150 e Start 150
  (R$ 200/dia; mínimo de duas diárias), com planos semanal (R$ 400) e mensal
  (R$ 1.300) para duas rodas. As regras de caução, quilometragem, excedente,
  cancelamento e proteções ficam configuradas na unidade.
- dois parceiros de guia turístico aprovados e afiliados ao estacionamento de Valença;
- uma empresa multi-serviço com estacionamento e locadora de carros/moto na mesma conta;
- escala de três operadores e taxas fictícias de homologação;
- cenários de estacionamento em pré-reserva, confirmada/paga, check-in,
  checkout concluído e pré-reserva expirada;
- uma unidade de estacionamento e uma locadora em Cotia-SP, no endereço
  Avenida Doutor Odair Pacheco Pedroso, 1393, com coordenadas de referência
  `-23.628874, -46.909681`, além de gestor e operador próprios. Essa unidade
  valida a busca manual por cidade e a descoberta de serviços em raio de 10 km.
- a locadora de Cotia possui reservas pendente, em check-in e concluída, para
  validar pagamento, vistoria e checkout.
- todos os parceiros do seed recebem entitlements pagos habilitados no ambiente
  de homologação (dashboard, financeiro, conveniência e locação), permitindo
  testar as telas sem uma compra real.
- a agência de turismo `This is Morro` vem com os passeios `Volta à Ilha`
  (R$ 350 por pessoa, lancha), `Passeio de 4x4` (R$ 130 por pessoa) e
  `Passeio de Quadriciclo` (R$ 350 compartilhado para duas pessoas ou R$ 550
  individual), além dos passeios de demonstração já existentes. As saídas
  são vinculadas às lanchas, veículo 4x4 e quadriciclo cadastrados, incluindo
  embarcações parceiras para os testes de capacidade e alocação.
- uma segunda agência de turismo independente, `Lolli Turismo`, com uma única
  unidade matriz do tipo `tourism_company` e gestor/operador próprios. Ela não
  recebe unidades de estacionamento, locadora ou outros módulos; filiais só
  são criadas quando o parceiro solicitar explicitamente um novo módulo.
- `Associação Atlética Ituana` é um parceiro separado do módulo de campos e
  quadras esportivas.

Para recriar o banco de dados de teste (a migração deve estar aplicada):

```bash
docker compose up -d mysql api
docker compose exec -T api python -m app.scripts.seed_mvp_data
```

Todos os usuários usam a senha `123456`:

| Perfil | E-mail |
| --- | --- |
| Admin do sistema | `admin@parkhere.test` |
| Gestor | `gestor@parkhere.test` |
| Operadores | `operador1@parkhere.test`, `operador2@parkhere.test`, `operador3@parkhere.test` |
| Cliente | `cliente@parkhere.test` |

Agências e quadras para homologação:

| Perfil | E-mail |
| --- | --- |
| Gestor This is Morro | `felipecesarmsp@gmail.com` |
| Gestor Lolli Turismo | `lolliturismo@gmail.com` |
| Operador Lolli Turismo | `operador.lolli@servicehub.test` |
| Gestor Associação Atlética Ituana | `ituelitegroup@gmail.com` |

Todos os usuários acima usam a senha `123456`.

Locação e guias:

| Perfil | E-mail |
| --- | --- |
| Gestor da locadora | `gestor.locadora@servicehub.test` |
| Gestor da empresa híbrida | `gestor.mobilidade@servicehub.test` |
| Gestor de Cotia | `gestor.cotia@servicehub.test` |
| Operador de Cotia | `operador.cotia@servicehub.test` |
| Guia turístico 1 | `guia1@servicehub.test` |
| Guia turístico 2 | `guia2@servicehub.test` |

Os valores são fictícios e o provedor de pagamento continua simulado até as
credenciais e o webhook de homologação serem configurados.
