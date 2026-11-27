# Especificação visual e funcional — Afiliado e Guia turístico

## Regra de implementação

As imagens aprovadas são referência de composição, hierarquia, cards, espaçamento
e responsividade. Antes de implementar uma alteração visual, conferir esta
especificação e a imagem de referência. Não substituir telas existentes nem
alterar rotas de outro módulo para adicionar estas telas.

Referências visuais:

- Afiliado: `exec-72919b54-e9fb-42a9-9543-7cabe4551e98.png`.
- Guia turístico: `exec-1e9c4ddf-2124-4037-8d25-5a62cde6956a.png`.

## Conceitos e permissão

| Perfil | Pode criar serviço próprio | Pode indicar parceiro | Página pública |
| --- | --- | --- | --- |
| Afiliado | Não | Somente parceiros que aprovaram o afiliado | Lista apenas indicações aprovadas |
| Guia turístico | Sim, para passeios guiados simples | Somente parceiros que aprovaram o guia | Combina passeios próprios e indicações aprovadas |

O vínculo de afiliação é **genérico**: `afiliado/guia ↔ parceiro ↔ serviço ou
unidade`, com `service_type`, `service_unit_id`, status, código e snapshot de
comissão. Ele não pertence ao módulo Turismo, apesar de Turismo ser um dos
serviços que poderá aprovar afiliados.

## Tela A — Minhas indicações (Afiliado)

### Estrutura desktop

1. Drawer azul-marinho: marca oficial existente, Início, Mapa de serviços,
   Minhas indicações (ativo), Empresas parceiras e Minha página.
2. Cabeçalho: título “Minhas indicações”, subtítulo de desempenho e perfil com
   nome/código público do afiliado.
3. Três métricas: reservas confirmadas, comissão a receber e cliques no link.
4. Área “Serviços das empresas parceiras”: cards em grade com imagem, selo
   “Parceiro aprovado”, nome, tipo, comissão e ação **Gerar link**.
5. Coluna direita: prévia da página pública contendo somente os parceiros
   aprovados para o afiliado.

### Estrutura mobile

1. AppBar compacta: menu, marca oficial, notificações e perfil.
2. Perfil, métricas em cards verticais e lista de parceiros.
3. Tela de marketplace independente com busca e filtros por tipo de serviço.
4. Tela de prévia pública independente.

### Ações e dados

- `Gerar link` gera URL rastreável com código de indicação e abre opções de
  compartilhar/copy; somente após aprovação do parceiro.
- Métricas usam eventos reais: clique, pré-reserva criada, reserva confirmada,
  comissão pendente/paga. Nunca usar números de exemplo em produção.
- Afiliado não vê botões de criar, editar ou operar passeios.

## Tela B — Meus passeios (Guia turístico)

### Estrutura desktop

1. Mesmo Drawer do Afiliado, com “Meus passeios”, “Agenda”, “Minhas
   indicações” e “Minha página”.
2. Calendário mensal à esquerda; resumo com passeios ativos, agendamentos e
   reservas confirmadas no topo.
3. Cards de passeio próprio: foto, título, descrição curta, duração,
   capacidade, próximo horário, reservas e ações **Editar** e **Ver agenda**.
4. Coluna “Minhas indicações” mostra parceiros aprovados separadamente de
   passeios próprios, com comissão e **Gerar link**.
5. Prévia pública mostra os blocos “Meus passeios guiados” e “Parceiros
   recomendados”, ambos com origem identificável.

### Estrutura mobile

1. Visão geral: métricas e atalhos para Meus passeios, Agenda e Indicações.
2. Agenda do passeio: data/hora, vagas/reservas e botão para adicionar horário
   quando o usuário tiver permissão de gestor.
3. Página pública: cabeçalho do guia, passeios próprios primeiro e indicações
   autorizadas depois.

### Ações e dados

- Só Guia/gestor autorizado pode criar ou editar passeio próprio.
- O botão de indicação usa o mesmo vínculo genérico de Afiliado.
- Agenda e reserva reutilizam o módulo de Turismo; não criar uma segunda
  reserva para guias.

## Componentes compartilhados

- `ServiceHubAppBar`: menu, marca oficial existente, notificação e perfil.
- `ServiceHubPartnerCard`: imagem, selo de aprovação, tipo, comissão e CTA.
- `ServiceHubMetricCard`: ícone, rótulo e número real.
- `PublicProfilePreview`: reutiliza os mesmos dados da rota pública.

## Critérios de aceite

1. Desktop >= 900 px usa Drawer e grade; mobile usa AppBar compacta e lista.
2. Nenhum texto, ícone ou botão apresenta overflow em 320 px, tablet ou web.
3. Afiliado jamais vê edição/criação de passeio.
4. Guia vê indicação e passeio próprio como áreas visualmente separadas.
5. Cards e métricas mostram loading, vazio e erro explícitos.
6. Nenhuma tela de Turismo, Estacionamento, Locadora ou Quadras é alterada
   para acomodar estas duas telas.
7. Todas as ações respeitam perfil e retorno do backend; o Flutter não decide
   aprovação, comissão, disponibilidade ou conversão.

## Ordem de implementação

1. Criar backend genérico de vínculo e eventos de indicação.
2. Atualizar seed: um afiliado, um guia e parceiros aprovados de tipos
   diferentes, sem reservas prontas.
3. Criar serviços/providers do Flutter.
4. Implementar Tela A fielmente, validar web/mobile.
5. Implementar Tela B fielmente, validar web/mobile.
6. Criar páginas públicas e links; executar testes de isolamento de tenant,
   permissão e conversão.
