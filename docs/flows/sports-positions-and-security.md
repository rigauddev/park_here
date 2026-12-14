# Posições esportivas, reservas e sinais de segurança

Este documento consolida duas decisões que não devem ser espalhadas em telas ou
strings soltas: o catálogo de posições esportivas e a futura camada de
detecção de credenciais expostas (honeytokens).

## Regra de alteração da reserva

- O titular pode incluir ou editar participantes até o instante de início
  (`starts_at`).
- A partir do início, e também após o término, a reserva fica somente para
  consulta, check-in/out e avaliação quando o fluxo permitir.
- O backend é a autoridade dessa regra; o Flutter apenas desabilita os botões
  e apresenta o motivo retornado pela API.
- A equipe do parceiro pode consultar a reserva, mas não deve contornar o
  limite temporal por uma chamada de cliente.

## Catálogo de posições

`SportsTeamAssignment.position` já existe como texto para não quebrar reservas
antigas. O próximo passo é criar um catálogo administrável, em vez de obrigar o
aplicativo a manter uma lista fixa:

```text
sports_position_catalog
  id, sport_code, field_type, code, name_pt, name_en,
  formation_slot, sort_order, is_active
```

Uma posição é válida quando o `sport_code`/`field_type` do catálogo corresponde
ao esporte da quadra. Posições personalizadas do parceiro continuam permitidas
para modalidades novas. Reservas antigas que possuem texto livre continuam
legíveis.

### Carga inicial sugerida

| Modalidade | Posições iniciais |
| --- | --- |
| Futebol / society | Goleiro, lateral direito, lateral esquerdo, zagueiro, volante, meia, ponta direita, ponta esquerda, atacante/centroavante |
| Futsal | Goleiro, fixo, ala direito, ala esquerdo, pivô |
| Handebol | Goleiro, ponta direita, ponta esquerda, armador central, armador direito, armador esquerdo, pivô |
| Basquete | Armador, ala-armador, ala, ala-pivô, pivô |
| Vôlei | Levantador, oposto, ponteiro, central, líbero |
| Beach volleyball | Defensor, bloqueador (funções, sem exigir uma posição fixa) |
| Tênis / beach tennis | Dupla 1, dupla 2, lado de saque, lado de recepção (opcional) |

No Flutter, a escalação deve selecionar a posição a partir desse catálogo e
mostrar as posições compatíveis com a modalidade. O parceiro pode desativar uma
posição; não deve apagar posições usadas por reservas históricas.

As regras oficiais de rotação e posições do vôlei devem ser tratadas como
referência de nomenclatura, não como validação rígida da escalação recreativa.
Consulte as [regras oficiais FIVB 2025–2028](https://www.fivb.com/wp-content/uploads/2025/01/FIVB-Volleyball_Rules2025_2028-EN.pdf).

## Modelo de conta, módulo e serviço

- **Conta/tenant:** parceiro jurídico e seus usuários.
- **Módulo/unidade:** operação do parceiro (matriz ou filial), com endereço,
  horário, taxas e configurações próprias.
- **Serviço/oferta:** aquilo que a unidade vende (por exemplo, Volta à Ilha,
  uma diária de veículo ou uma quadra).

O financeiro pode consolidar a conta ou filtrar uma unidade. A reserva deve
sempre apontar para a unidade e para o serviço/oferta quando o módulo possuir
ofertas. Não se deve usar o nome do parceiro como nome do serviço.

## Honeytokens (V2, somente planejamento)

Honeytokens serão sinais de alto valor para detectar acesso indevido, não
credenciais reais:

1. gerar tokens/URLs de isca por ambiente, sem permissões e sem acesso a
   pagamentos;
2. armazenar apenas hash, proprietário, origem e expiração;
3. registrar qualquer uso com IP, user-agent, request-id e tenant, sem guardar
   segredo em log;
4. enviar alerta para o monitoramento/incident response e revogar o token;
5. limitar reenvio, rotacionar iscas e testar o runbook.

Esse desenho segue a finalidade de detecção proativa descrita no [estudo da
ENISA sobre honeypots](https://www.enisa.europa.eu/sites/default/files/publications/ENISA_Honeypots_study.pdf),
as recomendações de [honeytokens da CrowdStrike](https://www.crowdstrike.com/en-us/cybersecurity-101/identity-security/honeytokens/)
e os conceitos de [tokens revogáveis do GitGuardian](https://docs.gitguardian.com/honeytoken/core-concepts).
Não colocaríamos um honeytoken em variáveis de Mercado Pago, SES, FCM ou no
`.env` de produção.

## Pendências explícitas

- Criar migration/CRUD do catálogo de posições e seed inicial.
- Associar `field_type`/esporte à unidade de quadra e validar a escalação.
- Definir um campo de nome personalizado da reserva (além do número curto) para
  todos os módulos, com regras de edição e visibilidade.
- Adicionar detalhes específicos de turismo e locação à central quando houver
  tela de detalhe própria; a central já lista reservas de todos os módulos.
