# Tela de login ServiceHub

Este é o contrato visual da tela de autenticação. A tela deve ser a mesma para
cliente e parceiro; o seletor dentro do cartão altera apenas o contexto de
acesso, sem duplicar a rota de login.

## Desktop

- Fundo em azul-marinho com mapa estilizado, rotas ciano tracejadas, pins e
  ícones de carro, moto, pedestre e serviços.
- Painel/hero à esquerda com o ícone oficial
  `assets/branding/servicehub_icon_transparent.svg`, o wordmark ServiceHub e
  os tipos de serviço (Estacionamento, Locação de veículos, Turismo e Campos
  e quadras).
- Cartão branco centralizado (não encostado na borda) com o wordmark, campos
  `E-mail ou usuário` e `Senha`, botão `Entrar`, `Criar conta`,
  `Esqueci minha senha` e links de download.
- Dentro do cartão, o seletor obrigatório tem duas opções: `Cliente — Buscar
  serviços` e `Parceiro — Gerir serviços`.

## Mobile

- O hero ocupa o fundo inteiro; o cartão branco é centralizado verticalmente e
  usa largura com margem segura de 16–24 px.
- O mesmo seletor Cliente/Parceiro permanece visível no cartão, assim como os
  campos, ações e ícones de serviços. Nunca renderizar o cartão em cima do
  outro nem ocultar uma das opções por causa da largura.

## Implementação atual

`lib/features/auth/pages/login_page.dart` contém `_AccessModeSelector`,
`_LoginBackgroundPainter`, `_ServiceHubHero` e `_ServiceHubBrand`. O asset da
marca é o SVG transparente oficial; não substituir por ícones antigos do
ParkHere.

## Publicação

Alterar Flutter não atualiza uma homologação já publicada automaticamente. É
necessário gerar `flutter build web --release`, copiar `build/web` para o
container web/Caddy e recriar o serviço. Para APK, gerar `flutter build apk
--release` usando as mesmas variáveis de API da homologação. Validar a tela em
desktop e em uma largura de telefone antes do deploy.

## Referências aprovadas

- Layout responsivo: `docs/branding/servicehub-login-preview.png` e a
  referência desktop/mobile `exec-d94881bf-55eb-4ac7-99a4-5b0c14d4a131.png`.
- Identidade oficial: `assets/branding/servicehub_icon_transparent.svg`.
- O redesign é exclusivamente visual: autenticação, validações, recuperação de
  senha, criação de conta, estados de carregamento, erros e navegação devem ser
  preservados.
- O seletor Cliente/Parceiro permanece dentro do cartão; não criar rotas de
  autenticação duplicadas.
- O template visual reutilizável foi registrado como
  `$artifact-template-servicehub-login-responsive` para futuras variações sem
  perder a composição aprovada.
