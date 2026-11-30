# Fluxo de gestão de serviços do parceiro

## Vocabulário obrigatório

| Termo | Significado |
| --- | --- |
| Módulo de serviço | Tipo de negócio suportado: estacionamento, locação veicular, turismo, campos e quadras ou lava-jato. |
| Unidade de serviço | Empresa/local criado pelo parceiro dentro de sua conta. A primeira é matriz e as demais são filiais. |
| Serviço oferecido | Item que o cliente reserva ou compra dentro de uma unidade: vaga, veículo, passeio, passagem, campo ou lavagem. |

## Entrada única para gestor

```mermaid
flowchart TD
  A[Minha empresa] --> B[Gestão de serviços]
  B --> C[Lista de unidades da conta]
  C --> D{Selecionar unidade}
  D --> E[Configuração comum]
  E --> F[Configuração específica do módulo]
  F --> G[Serviços oferecidos]
  G --> H[Reservas e operação]
```

Nenhuma unidade deve ser aberta diretamente por um menu global usando o tipo da
matriz. O gestor escolhe explicitamente a unidade; isso preserva a conta que
tem estacionamento e locadora, por exemplo.

## Configuração comum

1. Identidade, logo e dados da unidade.
2. Endereço e geolocalização.
3. Horários de funcionamento.
4. Operadores e permissões.
5. Regras de reserva, cancelamento e taxas.
6. Afiliados, documentos e termos.
7. Publicação.

## Configuração específica

| Módulo | Serviços oferecidos | Tela operacional |
| --- | --- | --- |
| Estacionamento | vagas e adicionais | mapa de vagas e reservas |
| Locação veicular | veículos, acessórios e proteções | retiradas, devoluções e revisão |
| Turismo | passeios, passagens, saídas e frota | calendário, embarque e itinerário |
| Campos e quadras | campos, modalidades e horários | agenda de uso e encerramentos |
| Lava-jato | pacotes por porte de veículo | agenda e execução |

## Critérios de aceite do MVP

- Um gestor com uma ou mais unidades sempre começa em **Minha empresa**.
- A lista informa matriz/filial, tipo do módulo e status de publicação.
- Conveniência é habilitada por unidade, nunca globalmente pelo tenant.
- A diária de locação pertence ao veículo; taxa, cancelamento, proteção e
  acessórios pertencem à configuração da locadora.
- Operadores veem somente a unidade autorizada, sem edição de configuração.
