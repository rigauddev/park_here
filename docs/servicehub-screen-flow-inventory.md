# Inventário de telas e fluxos do ServiceHub

Este inventário é a referência de implementação visual. Uma imagem aprovada é
uma especificação de tela: seus blocos, hierarquia, estados e ações precisam
existir no Flutter para web e mobile antes de a tela ser considerada pronta.
Não substitua uma tela existente sem preservar o fluxo funcional descrito aqui.

## Princípios de navegação

```mermaid
flowchart TD
  Login[Login/MFA] --> Role{Tipo de conta}
  Role --> Client[Cliente: mapa e central de reservas]
  Role --> Affiliate[Afiliado: indicações]
  Role --> Guide[Guia turístico: passeios próprios + indicações]
  Role --> Partner[Gestor/operador: módulos contratados]
  Partner --> Rental[Locação veicular]
  Partner --> Tourism[Agência de turismo]
  Partner --> Parking[Estacionamento]
  Partner --> Sports[Campos e quadras]
```

## Convenção transitória de pagamento do MVP

Enquanto Mercado Pago não estiver integrado, uma tela de pagamento deve
registrar somente a **forma escolhida**. Nenhum componente poderá mostrar QR
Code, link de cartão, mensagem de aprovação ou status `Pago` por uma ação
local. A reserva segue pendente de confirmação financeira e o Financeiro só
considera receita quando a confirmação autenticada existir. Consulte
`docs/flows/payment-registration-mvp.md`.

Regras:

- **Afiliado** não é guia, não é parceiro operacional e não vê escala, ponto,
  caixa, estacionamento, frota ou cadastro de passeios.
- **Guia turístico** pode divulgar serviços de parceiros aprovados e publicar
  somente os próprios passeios guiados.
- **Gestor/operador de parceiro** vê apenas o módulo e a unidade a que está
  autorizado. Gestão e operação são áreas distintas.
- Para uma empresa com mais de um serviço, o drawer agrupa a operação por nome
  da unidade e tipo de serviço; financeiro e dashboard oferecem consolidado e
  filtros por serviço.

## Afiliado — referência aprovada

Fontes visuais: `exec-42c222d4`, `exec-72919b54`.

### Tela: Minhas indicações (web)

| Bloco | Dados/API | Ação |
| --- | --- | --- |
| Drawer azul | Minhas indicações, Marketplace, Minha página pública, Ganhos e saques, Materiais, Perfil | navegação do afiliado; nunca exibir operação de parceiro |
| Cabeçalho do perfil | nome, avatar, código público | editar perfil público |
| Métricas | reservas convertidas, comissão, cliques | abre filtros/relatórios próprios |
| Marketplace | somente `approved` em `affiliate_service_links` | abrir detalhe e gerar link |
| Card de parceiro | foto, serviço, cidade, comissão | link para WhatsApp ou página de reserva com código |
| Prévia lateral | capa, avatar, serviços selecionados, link público | copiar/compartilhar |

### Tela mobile

Mesma ordem, com navegação inferior: **Indicações**, **Marketplace**, **Página
pública**, **Ganhos**. Cards ficam em uma coluna; a prévia pública abre como
tela própria. Não esconder métricas, comissão nem CTA de gerar link.

### Estado atual

- Backend: vínculo genérico por serviço e endpoints de links/métricas já
  existem.
- Flutter: há uma primeira tela funcional de indicações.
- Drawer exclusivo e páginas distintas para **Minhas indicações**,
  **Empresas parceiras** e **Minha página pública** são obrigatórios. Ponto,
  escala, caixa e operação nunca aparecem para afiliados.
- O link abre a página inicial do serviço e transporta `affiliate` +
  `ref_link`; a conversão é registrada somente quando esses dados chegam ao
  request de criação da reserva.

## Guia turístico — referência aprovada

Fonte visual: `exec-1e9c4ddf`.

```mermaid
flowchart LR
  GuideHome[Meus passeios] --> OwnTours[Cadastro e edição de passeios próprios]
  GuideHome --> Agenda[Agenda/horários]
  GuideHome --> Referrals[Minhas indicações]
  Referrals --> Approved[Parceiros aprovados]
  GuideHome --> PublicPage[Minha página pública]
```

### Tela web

- Drawer: Início, Meus passeios, Agenda, Minhas indicações, Minha página.
- Calendário mensal e resumo de passeios/agendamentos/reservas.
- Lista dos passeios próprios com foto, duração, capacidade, próximo horário,
  reservas e ações **Editar** e **Ver agenda**.
- Coluna de indicações com cards dos parceiros aprovados e CTA de gerar link.
- Prévia lateral da página pública com passeios próprios e parceiros
  recomendados.

### Diferença obrigatória em relação ao Afiliado

| Recurso | Afiliado | Guia |
| --- | --- | --- |
| Publicar passeio próprio | Não | Sim |
| Agenda de passeios próprios | Não | Sim |
| Indicar parceiro aprovado | Sim | Sim |
| Gestão operacional de agência | Não | Não, exceto seus próprios passeios guiados |
| Escala/ponto/caixa | Não | Não por padrão |

## Locação veicular — fluxo alvo do MVP

Fonte documental: `docs/rental-flow.md`.

### Fluxo de criação e ativação de uma locadora

O cadastro base do parceiro **não é duplicado**. A etapa abaixo é exibida no
primeiro acesso aprovado ao serviço `vehicle_rental`, ou posteriormente pelo
gestor em **Gestão do serviço → Configurar locadora**.

```mermaid
flowchart TD
  A[Cadastro do parceiro existente] --> B[Validação de e-mail e documentos]
  B --> C{Aprovação administrativa}
  C -->|Pendente| D[Tela de análise documental]
  C -->|Aprovado| E[Primeiro login do gestor]
  E --> F[Dados do serviço: identidade e endereço já cadastrados]
  F --> G[Horários e disponibilidade]
  G --> H[Reserva e cancelamento: taxa fixa ou percentual, reembolso]
  H --> I[Proteções e acessórios]
  I --> J[Termos em PDF e publicação]
  J --> K[Frota: grupos, veículos, documentos e manutenção]
  K --> L[Catálogo público de veículos]
  L --> M[Reservas e operação: pagamento, retirada, vistoria, devolução]
```

### Tela aprovada: Configuração da locadora

Fonte visual: `exec-c412b66a`.

| Etapa | Persistência | Responsável | Resultado |
| --- | --- | --- | --- |
| Dados do serviço | dados do serviço criado no cadastro parceiro | gestor | não cria outra empresa |
| Horários e disponibilidade | `rental_companies.operating_hours` | gestor | consulta de períodos disponíveis respeita agenda e 3h de revisão/limpeza |
| Reserva e cancelamento | `rental_companies.settings_json`; taxa por reserva | gestor | taxa fixa/percentual e política informada ao cliente |
| Proteções e acessórios | proteções em `settings_json`; acessórios em `rental_items` | gestor | básica obrigatória; opcionais agregados à diária |
| Termos e publicação | PDF protegido por locadora | gestor | cliente lê antes de aceitar a reserva |

### Navegação da locadora

- **Gestão do parceiro:** Painel, Dados da empresa, Equipe e acessos.
- **Serviços:** nome da locadora → Configurar locadora, Gestão da frota,
  Serviços ativos.
- **Operação:** Reservas de locação → confirmar, liberar veículo, check-in,
  pagamento complementar, checkout, revisão breve e retorno à disponibilidade.
  A tela **Operação da frota** apresenta agenda de sete dias, filas de retirada
  e devolução e uma fila explícita de veículos em revisão; a ação de liberar
  somente aparece após a devolução.
- **Funcionalidades contratáveis:** Financeiro, Departamento pessoal,
  Dashboard inteligente e Conveniência. Conveniência separa inventário de
  **uso interno** e de **revenda**, inclusive quando importar XML de NF.

```mermaid
flowchart TD
  Setup[Gestor configura serviço] --> Fleet[Frota, grupos, tarifas, proteção, acessórios, termos]
  Fleet --> Catalog[Cliente vê veículos disponíveis]
  Catalog --> Quote[Escolhe retirada/devolução]
  Quote --> Hold[API valida disponibilidade e calcula valor]
  Hold --> Payment{Forma de pagamento}
  Payment --> Full[Total pago: reserva confirmada]
  Payment --> Fee[Taxa paga: aguarda confirmação]
  Full --> Pickup[Operação: retirada]
  Fee --> Review[Operador confirma/cancela]
  Review --> Pickup
  Pickup --> Checkin[5 fotos + km + itens + contrato]
  Checkin --> Active[Em locação]
  Active --> Return[Devolução: km, fotos, ocorrências]
  Return --> Inspection[Vistoria breve e lavagem]
  Inspection --> Available[Disponível ou manutenção]
```

### Páginas existentes reutilizáveis

| Tela existente | Papel correto | Situação |
| --- | --- | --- |
| `RentalCompaniesPage` | lista de locadoras | reutilizar |
| `RentalCompanyPage` | cliente: catálogo, filtro de período e reserva | revisar composição web/mobile |
| `RentalManagementPage` | gestor: frota, grupos, acessórios, manutenção | separar da operação; diária é sempre individual por veículo |
| `RentalReservationsPage` | operador: reserva, pagamento pendente, retirada e devolução | evoluir para calendário operacional |
| Backend rentals | veículos, grupos, planos, acessórios, contrato, manutenção, multas, alertas, reserva, pagamento, check-in e checkout | manter contratos existentes |

### Telas a desenhar e implementar, uma por vez

1. **Configuração da locadora**: etapas de horário, regras de cancelamento,
   taxa de reserva, proteções, acessórios, termos/arquivo PDF e afiliados.
2. **Gestão da frota**: cards por veículo, manutenção, multas, documentos,
   disponibilidade e bloqueio de categoria.
3. **Operação da locadora**: calendário, retiradas do dia, devoluções do dia,
   saldo pendente, upgrade/substituição e CTA de abrir vistoria.
4. **Retirada**: check-in em etapas: quilometragem, cinco fotos, itens,
   combustível, aceite/contrato.
5. **Devolução e liberação**: fotos, quilometragem, ocorrências, revisão
   breve, lavagem e decisão disponível/manutenção.
6. **Cliente — catálogo/reserva**: cards responsivos, carrossel de fotos,
   período separado em retirada/devolução, resumo, proteções e pagamento.

## Multas e manutenção da frota

- Multa deve ficar vinculada ao veículo, data/hora da ocorrência e, quando o
  período de locação coincidir, à reserva responsável.
- Manutenção tem tipo, km atual, km de próxima revisão, peças, custo, notas e
  fotos; custo gera saída no financeiro.
- Alertas exibem revisão próxima, vencida e multa sem responsável.
- No MVP, a consulta externa de multas fica preparada como rotina diária e o
  cadastro/associação manual permanece disponível.

## Ordem de execução aprovada

1. Finalizar a interface fiel de **Afiliado** e o drawer por papel.
2. Finalizar a interface fiel de **Guia turístico** sem misturá-la ao afiliado.
3. Desenhar a tela de **Configuração da locadora** (web e mobile) e só então
   implementá-la.
4. Implementar **Gestão da frota** e **Operação da locadora** separadas.
5. Ajustar catálogo e reserva do cliente.
6. Executar fluxo completo de reserva, pagamento simulado, retirada,
   devolução, manutenção e multa.
