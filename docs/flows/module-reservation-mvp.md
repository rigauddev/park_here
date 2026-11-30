# Contrato mínimo de reservas por módulo

Este documento define o bloqueio de escopo antes da integração real de
pagamentos. Turismo e locação veicular só entram na fase Mercado Pago depois de
atenderem todos os critérios desta página, tanto no app quanto na API.

## Fluxo comum

```mermaid
flowchart LR
  A[Cliente escolhe serviço oferecido] --> B[Consulta disponibilidade]
  B --> C[Cria pré-reserva]
  C --> D[Intenção de pagamento]
  D --> E[Confirmação autenticada do provedor]
  E --> F[Reserva confirmada]
  F --> G[Operação do parceiro]
  G --> H[Conclusão e financeiro]
```

Uma pré-reserva nunca se torna confirmada somente por ação visual do Flutter.
Quando Mercado Pago estiver ativo, apenas o webhook validado poderá realizar a
transição de pagamento/confirmada.

## Responsabilidades por perfil

| Perfil | Direitos mínimos |
| --- | --- |
| Cliente | Consultar disponibilidade, criar pré-reserva, aceitar termos, acompanhar e cancelar dentro da política. |
| Operador da unidade | Criar reserva em nome do cliente, atender reservas da unidade autorizada e executar operação permitida. Não altera regras comerciais. |
| Gestor | Configurar dados comuns e específicos da unidade, ofertas, equipe, regras, reservas, repasses e relatórios. |

Operadores só podem receber rotas da unidade escalada ou atribuída. Gestores
podem selecionar a unidade em **Minha empresa → Gestão de serviços**.

## Locação veicular

| Etapa | Critério de aceite |
| --- | --- |
| Configuração | Gestor configura horários, taxa de reserva, cancelamento, proteções, acessórios e termos. |
| Frota | Veículo tem diária própria, documentos, grupo comercial e status operacional. |
| Reserva | Cliente ou operador escolhe veículo e período válido; disponibilidade considera reserva existente e intervalo de preparação. |
| Retirada | Equipe registra contrato/aceites, quilometragem e cinco fotos obrigatórias. |
| Devolução | Equipe registra quilometragem, ocorrências e envia veículo para inspeção. |
| Liberação | Veículo volta a disponível apenas depois da revisão breve. |

## Turismo

| Etapa | Critério de aceite |
| --- | --- |
| Configuração | Gestor cadastra unidade, horários, regras, comissões, frota, passeios/passagens e saídas. |
| Reserva | Cliente ou operador escolhe passeio, data e uma saída/veículo com vagas disponíveis. |
| Passageiros | Uma reserva representa uma pessoa ou grupo; participantes possuem dados individuais e status de pagamento/check-in. |
| Operação | Equipe faz check-in do veículo, registra cinco fotos, combustível e medidor quando aplicável. |
| Embarque | Operador valida QR Code individual e acompanha participantes da saída. |
| Conclusão | Operador encerra somente saída atribuída; reserva, comissões e financeiro preservam snapshots. |

## Financeiro e repasses

- Cada lançamento aponta para unidade, módulo e conta financeira.
- Taxa da plataforma, saldo do parceiro e comissão são valores distintos.
- Comissão de afiliado/operador é um saldo **a pagar** até a confirmação do
  provedor e futura política de split.
- Relatórios devem filtrar por unidade, módulo, período e origem.

## Ordem de validação manual

1. Gestor configura uma unidade demo.
2. Cliente cria uma pré-reserva.
3. Operador localiza a reserva da própria unidade e cria/atualiza uma reserva.
4. Simulação de pagamento deixa rastros financeiros sem confirmar por engano.
5. Operação conclui o serviço.
6. Gestor confere reserva, taxas e repasses no financeiro da unidade.
