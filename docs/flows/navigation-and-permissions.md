# Navegação e permissões do ServiceHub

## Fonte única de navegação

Web e mobile devem receber a mesma lista de destinos gerada por:

1. papel autenticado;
2. permissões efetivas;
3. unidades de serviço autorizadas;
4. funcionalidades contratadas por unidade.

O renderer muda por plataforma (rail no web, drawer/bottom navigation no
mobile), mas não decide permissões nem cria destinos próprios.

## Matriz de menus

| Papel | Navegação principal | Não exibir |
| --- | --- | --- |
| Cliente | Início/mapa, Explorar serviços, Minhas reservas, Perfil/carteira | gestão, escala, operação, caixa |
| Gestor parceiro | Minha empresa, Gestão de serviços, Operação por unidade, Funcionalidades | unidades de terceiros |
| Operador | Operação e reservas da unidade liberada, Minha escala, Meu ponto, Perfil | configuração, financeiro, outras unidades |
| Afiliado | Minhas indicações, Empresas parceiras, Página pública, Ganhos, Materiais, Perfil | escala, ponto, caixa, frota, gestão de parceiro |
| Guia turístico | Meus passeios, Agenda, Indicações, Página pública | operação de empresa turística de terceiros |
| Admin | gestão da plataforma, aprovações, taxas, funcionalidades, auditoria | dados sem escopo administrativo |

## Catálogo público de serviços

O cliente não navega por uma unidade específica no drawer. As categorias são
filtros de descoberta:

- **Turismo:** agências, guias e passeios publicados.
- **Mobilidade:** estacionamentos, locadoras e lava-jatos.
- **Esportes:** campos e quadras.

Ao selecionar uma categoria, o mapa/lista retorna todos os parceiros daquele
tipo na região; só então o cliente abre a página de um parceiro.

## App bar

- Web: app bar contextual permanente, com título da área, notificações e
  perfil; rail lateral é o menu principal.
- Mobile: app bar contextual com voltar/abrir drawer, título e notificações.
- Câmera, scanner, rota, check-in, checkout e pagamento são experiências
  imersivas e podem ocultar a app bar, preservando um retorno explícito.
- Bottom navigation contém destinos principais do papel; drawer contém ações
  secundárias. O mesmo destino não deve aparecer em ambos sem justificativa.
