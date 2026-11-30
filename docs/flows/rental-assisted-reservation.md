# Locadora: reserva assistida e cadastro presencial do cliente

## Objetivo

Permitir que gestor ou operador da locadora crie uma pré-reserva para um
cliente ainda não cadastrado sem criar uma conta local ou uma credencial
exposta. O mesmo fluxo também reaproveita uma conta existente encontrada por
CPF.

## Fluxo operacional

```mermaid
flowchart TD
  A[Operador abre Reservas da locadora] --> B{Cliente localizado pelo CPF?}
  B -- Sim --> C[Confere o cadastro de locação]
  B -- Não --> D[Dados reais: nome, CPF, e-mail, telefone e CNH]
  D --> E[Registra consentimento]
  E --> F[Captura foto ao vivo pela câmera]
  F --> G[Anexa CNH PDF ou imagem]
  G --> H[Conta de cliente e perfil de locação]
  H --> I[Link de ativação de uso único, válido por 48 h]
  C --> J[Seleciona veículo, período, proteção obrigatória e extras]
  I --> J
  J --> K{Política de aceite da locadora}
  K -- Automático --> L[Pré-reserva aprovada pela disponibilidade]
  K -- Manual --> M[Fila operacional de aceite]
  M --> N[Equipe aceita e revalida a agenda]
  L --> O[Resumo da pré-reserva]
  N --> O
  O --> P[Contrato padrão + anexo próprio da locadora]
  P --> Q[Imprime/compartilha contrato]
  Q --> R[Pagamento confirmado futuramente pelo provedor]
  R --> S[Reserva confirmada e retirada com vistoria]
```

## Regras e permissões

- Apenas gestor, operador atribuído à locadora ou administrador da plataforma
  podem pesquisar/cadastrar cliente e enviar documentos.
- A busca devolve o mínimo necessário para identificação: nome, CPF, e-mail e
  telefone. Não devolve arquivos, tokens, senha ou dados de pagamento.
- A reserva criada pela equipe exige `customer_user_id`, CNH anexada e foto ao
  vivo registrada. Sem esses itens, a API rejeita a criação.
- A foto deve ser aberta pela câmera no Flutter; não há seletor de galeria
  neste passo. O servidor valida tipo/tamanho e mantém trilha de quem fez a
  captura, mas não consegue provar a origem física da imagem.
- A foto é evidência operacional. **Não há reconhecimento facial, comparação
  biométrica ou decisão automatizada no MVP.** Uma eventual funcionalidade de
  biometria depende de projeto separado, DPIA/avaliação de impacto e revisão
  jurídica.
- A conta criada no atendimento recebe um link de ativação de uso único com
  expiração de 48 horas. A senha aleatória interna nunca é exibida, enviada por
  e-mail ou registrada em log. O cliente cria a própria senha no primeiro
  acesso.
- Gestor/operador pode imprimir ou compartilhar o resumo com a minuta padrão;
  o PDF próprio anexado pela locadora fica vinculado ao contrato como anexo.
  A concatenação binária dos dois PDFs é uma evolução de geração documental e
  não deve ser simulada como se já estivesse concluída.
- A locadora escolhe em Configurações entre `automatic` (a disponibilidade
  aprova a pré-reserva) e `manual` (a pré-reserva entra na fila de aceite).
  O aceite manual reconsulta a agenda antes de aprovar; uma solicitação que
  aguarda aceite não bloqueia o veículo até ser aceita.

## Contrato padrão

A minuta padrão registra partes, veículo, período, retirada/devolução,
proteções, cancelamento e finalidade dos dados. Ela é apenas uma base
operacional: cada locadora deve submeter seu contrato e sua política de
cancelamento a revisão jurídica antes de publicação.

## APIs

- `POST /rentals/customers`: cria/reaproveita o cliente e seu perfil de
  locação.
- `POST /rentals/companies/{company_id}/customers/{customer_id}/verification/live-face`:
  recebe exclusivamente a foto capturada no atendimento.
- `POST /rentals/companies/{company_id}/customers/{customer_id}/verification/cnh`:
  recebe CNH em PDF/JPG/PNG.
- `GET /rentals/companies/{company_id}/customers/{customer_id}/verification/{live-face|cnh}`:
  leitura autorizada da evidência.
- `POST /auth/password/activate-first-access`: consome o link de ativação e
  define a nova senha.
- `POST /rentals/reservations/{id}/approve`: aceita uma solicitação que está
  na fila manual e revalida a disponibilidade do veículo.

## Cenários de aceite

1. CPF já cadastrado: a equipe reutiliza a conta, mas completa os documentos
   específicos da locação se estiverem ausentes.
2. E-mail ou telefone pertencem a outra pessoa: a API recusa o cadastro para
   impedir tomada de conta e orienta a pesquisa pelo CPF.
3. E-mail não entregue: o cadastro permanece criado, com retorno
   `activation_email_pending`; a equipe deve reenviar a ativação por um fluxo
   auditado posterior, sem revelar senha.
4. Link expirado/usado: o cliente não consegue ativar; uma nova ativação deve
   invalidar a anterior.
