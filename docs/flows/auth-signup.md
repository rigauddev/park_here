# Fluxo de cadastro de cliente e parceiro

## Cliente

1. O formulário valida e-mail, CPF e telefone antes do envio.
2. E-mail e telefone são únicos; conflito retorna `409` sem criar usuário.
3. A foto de perfil é opcional, aparece em prévia circular e pode ser trocada
   antes do envio. No primeiro acesso ela permanece local até existir endpoint
   de mídia autenticado.
4. O backend cria o cliente em uma única transação e só então retorna tokens.
5. A entrega de e-mail é assíncrona/tolerante a falha: indisponibilidade do
   provedor não desfaz a conta criada.

## Parceiro

1. O formulário valida módulo, documento, e-mail, telefone e documentos.
2. `POST /partners/signup` cria usuário, tenant, perfil, contas e documentos
   na mesma transação; qualquer erro faz rollback e remove arquivos temporários.
3. O perfil começa pendente de análise e não é publicado no mapa até aprovação.
4. O campo `is_map_visible` é criado pela migration
   `ae5f6a7b8c9d_partner_map_visibility`.
5. Em homologação, aplicar sempre `alembic upgrade head` antes do seed.

## Critérios de aceite

- cadastro duplicado retorna erro de campo, sem resposta 500;
- e-mails de homologação como `usuario@servicehub.test` são aceitos; e-mails
  reais continuam com validação sintática normal;
- erro de migration é detectado no deploy, não durante o primeiro cadastro;
- reinvio após falha de e-mail não duplica tenant ou usuário;
- foto de perfil pode ser visualizada e substituída antes de concluir.
