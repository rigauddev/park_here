# Operação offline e impressão

## Objetivo

Permitir que uma unidade continue operando durante uma interrupção de rede,
sem transformar uma operação local em confirmação financeira falsa.

## Fluxo offline

Offline não confirma cobrança, split ou repasse. O terminal local registra uma
operação pendente com identificador idempotente e a mostra ao operador; quando
a rede voltar, a fila sincroniza com o servidor e somente a resposta do
servidor muda o estado para confirmado.

1. O operador abre o módulo enquanto há rede; o app baixa agenda, frota,
   reservas, catálogo, estoque e regras vigentes.
2. Sem rede, o app mostra um indicador offline e grava comandos assinados com
   `idempotency_key`.
3. Reserva operacional, check-in, checkout, venda de PDV e baixa de estoque
   podem ser registrados localmente.
4. Cada comando recebe estado `pending_sync`; o operador pode imprimir um
   comprovante operacional com QR Code de conferência.
5. Ao voltar a rede, o sincronizador envia na ordem: cadastros, reservas,
   check-in, checkout, vendas e estoque. O servidor deduplica pela chave.
6. Pagamento online, split, repasse e confirmação fiscal só são concluídos
   depois da resposta do backend/provedor.

## Conflitos e segurança

- reserva conflitante vira pendência para decisão do gestor;
- estoque nunca pode ficar negativo sem permissão explícita;
- a fila local é cifrada e expira conforme a política de retenção;
- auditoria registra operador, dispositivo, horário local e horário recebido;
- logout revoga a fila não sincronizada conforme a política definida.

## Impressão

O navegador e o app não devem falar diretamente com USB. Um agente local
autenticado recebe um payload assinado e imprime na Epson TM-T20X via ESC/POS.
O agente precisa expor somente descoberta, status, impressão e reimpressão
idempotente; nunca deve receber token de administrador.

## Critérios de aceite

- criar uma reserva offline e sincronizá-la uma única vez;
- fazer check-in e checkout offline e atualizar o card após sincronização;
- vender item no PDV offline e refletir estoque sem duplicação;
- imprimir recibo operacional e reimprimir pelo mesmo identificador;
- desligar a rede durante cada etapa e recuperar sem perda de dados.
