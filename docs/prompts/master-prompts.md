# Prompts Master

## Produto

```text
Use $parkhere-product-owner.
Contexto: ParkHere e um gestor de estacionamentos e servicos adicionais. O MVP deve permitir busca de vagas, reserva, servicos extras, pagamento, check-in e checkout manual/app/portaria. Leitura de placa e reconhecimento facial sao V2.
Tarefa: transforme a ideia abaixo em requisitos funcionais, regras de negocio, criterios de aceite e impacto no roadmap.
Ideia:
```

## Backend

```text
Use $parkhere-backend-api.
Leia docs/product-overview.md, docs/features.md e docs/architecture.md.
Tarefa: implemente a funcionalidade abaixo no FastAPI seguindo a arquitetura modular do repo. Inclua modelos, schemas, rotas, service, migration Alembic quando necessario e testes ou validacao minima.
Ao concluir, atualize docs/api-contracts.md quando request/response mudar, atualize seed quando houver novo campo/cenario, limpe caches/artefatos que nao devem ser versionados e atualize docs/roadmap quando houver impacto de produto. O seed de homologação deve permanecer sem reservas pré-criadas, mas conter todos os parceiros, taxas, permissões, frota, serviços, operadores, clientes e ao menos três afiliados necessários para validar manualmente cada fluxo novo.
Funcionalidade:
```

## Flutter

```text
Use $parkhere-flutter-app.
Leia docs/features.md e docs/architecture.md.
Tarefa: implemente ou ajuste o fluxo abaixo no app Flutter usando Riverpod e a estrutura por features existente. Evite regra de negocio pesada em widgets e mantenha modelos alinhados ao backend.
Ao concluir, rode format/analyze quando possivel, confirme que os modelos batem com docs/api-contracts.md, limpe caches/artefatos que nao devem ser versionados e atualize docs/roadmap quando houver impacto de produto.
Fluxo:
```

## QA/Review

```text
Use $parkhere-qa-reviewer.
Revise a mudanca abaixo no ParkHere como code review. Priorize bugs, regressao funcional, risco de negocio, seguranca, multi-tenancy e testes faltantes. Responda com achados por severidade e recomendacoes objetivas.
Mudanca:
```

## Publicacao Mobile

```text
Leia docs/store-publication-readiness.md e confirme as fontes oficiais atuais da Apple e Google antes de concluir.
Contexto: ParkHere coleta dados de usuario, documentos, veiculos, localizacao, pagamentos, reservas e futuramente podera usar leitura de placa/reconhecimento facial.
Tarefa: revise a funcionalidade abaixo para garantir aderencia a Play Store, App Store, LGPD, permissoes, privacidade, login, recuperacao de senha, MFA, pagamentos e textos PT-BR/EN. Liste ajustes obrigatorios antes de build de loja.
Funcionalidade:
```

## Planejamento De Sprint

```text
Use $parkhere-product-owner e considere as skills $parkhere-backend-api, $parkhere-flutter-app e $parkhere-qa-reviewer.
Monte uma sprint de uma semana para o MVP do ParkHere. Separe tarefas por backend, Flutter, QA e documentacao. Inclua dependencias e ordem recomendada.
```

## Regras obrigatórias de execução

```text
Priorize sempre a experiência mobile e valide também larguras comuns de tablet e web.
Protótipos HTML, imagens e mockups aprovados são somente referências visuais e de
fluxo. Nunca conecte um arquivo HTML ao aplicativo nem marque o protótipo como
implementado por ele existir em `docs/prototypes`. Recrie cada tela como widgets
Flutter responsivos, reutilizando os componentes e contratos existentes, e ligue
os botões às rotas Flutter e endpoints reais. O resumo final deve informar, por
tela, o arquivo Dart, a rota e os endpoints realmente integrados; telas ainda
referenciais devem ser explicitamente marcadas como pendentes.
Após alterações grandes ou que afetem dependências, rebuildar os containers com docker compose up -d --build.
Quando houver alteração de modelo ou schema, executar as migrations Alembic e confirmar a revisão atual.
Rodar flutter analyze, flutter test e validações do backend antes do commit. Separar commits por bloco funcional.
No MVP da VPS, arquivos e fotos devem ser gravados no volume persistente local do Docker e o caminho relativo salvo no banco; manter a estrutura preparada para futura migração para object storage.

## Controle obrigatório de tarefas e continuidade

Antes de codificar qualquer solicitação:

1. localizar o fluxo existente e suas duplicações;
2. transformar a solicitação em tarefas pequenas, dependências, critérios de
   aceite e riscos;
3. atualizar `docs/task-status.md` com o bloco como **planejado**;
4. executar backend, Flutter, QA e documentação na ordem necessária.

Para hardware, fiscal, pagamentos, legislação ou provedores externos, pesquisar
primeiro documentação oficial e registrar fonte, versão e limitações no fluxo;
perguntas que alterem a regra de negócio devem ser listadas antes do código.

Depois de cada bloco:

- atualizar o status de cada tarefa (`concluída`, `em andamento`, `pausada` ou
  `backlog`) e o percentual estimado;
- registrar o que foi alterado, testes executados, pendências e decisão de
  não implementação;
- atualizar `docs/roadmap.md`, `docs/api-contracts.md` e seeds quando aplicável;
- incluir no resumo final as tarefas concluídas, em andamento, pausadas e da
  próxima fila. Nunca apresentar uma tela/protótipo como implementado sem
  apontar a rota, os componentes e os endpoints realmente ligados.
```

## Marketing e conteúdo

```text
Use $parkhere-marketing.
Leia docs/marketing/product-facts.md, docs/marketing/ideas.md e os documentos de produto.
Crie o material em português e inglês, distinguindo o que já existe no MVP, o que está
em homologação e o que é roadmap. Não invente clientes, cobertura ou integrações.
Atualize o backlog de ideias quando surgir uma nova oportunidade.
Pedido:
```
