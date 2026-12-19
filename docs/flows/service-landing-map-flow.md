# Fluxo público: mapa até a página da unidade

```mermaid
flowchart TD
  A[Cliente abre o mapa] --> B[Seleciona um marcador de parceiro]
  B --> C[Seleciona Acessar página]
  C --> D[Página pública da unidade escolhida]
  D --> E[Banner e nome do parceiro]
  E --> F[Cards dos serviços ofertados]
  F --> G[Saiba mais]
  F --> H[Reservar]
  H --> I[Fluxo específico do módulo]
  I --> J[Resumo e pagamento]
  J --> K[Minha reserva]
```

## Regra

O marcador já representa uma unidade/módulo. Depois de clicar em **Acessar página**,
não existe uma tela intermediária para escolher novamente o parceiro ou o módulo.
O cabeçalho da página mostra o nome, banner e identidade da unidade. Cada card
mostra somente um serviço real cadastrado (passeio, veículo/grupo, plano de
estacionamento, quadra etc.), com foto, descrição, condições e botão **Reservar**.

## Responsividade

- Web/tablet: cards em grade, com banner horizontal.
- Celular e dobrável: cards em uma coluna ou duas colunas quando houver largura;
  o calendário reduz para semana quando o mês não couber.
- Os dados omitidos pelo parceiro não aparecem no card.
