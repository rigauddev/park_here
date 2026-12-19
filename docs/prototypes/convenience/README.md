# Protótipos da conveniência

O fluxo foi separado por papel e por etapa:

1. `convenience-product-catalog.html`: gestor cria/edita produtos com descrição,
   foto, preço e setor; o cardápio não duplica produtos.
2. `convenience-menu-day.html`: gestor escolhe os produtos disponíveis hoje ou
   em uma programação semanal e organiza por categorias (pratos, bebidas,
   lanchonete e bebidas não alcoólicas), sem tratar “fim de semana” como uma
   categoria.
3. `convenience-customer-menu.html`: cliente acessa o menu na reserva/comanda e
   envia o pedido.
4. `convenience-waiter.html`: garçom acompanha pedidos e setores de preparo.
5. `../convenience-pos-main.html`, `convenience-pos-receipt.html` e
   `convenience-pos-sales-summary.html`: caixa fecha a comanda, recebe e gera o
   comprovante.

Os HTMLs são referências visuais. A implementação Flutter deve manter essas
etapas e oferecer o mesmo fluxo em web, tablet e celular.
